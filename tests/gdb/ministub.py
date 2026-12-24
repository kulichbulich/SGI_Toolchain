#!/usr/bin/env python3
"""A remote GDB target for one MIPS N32 program, without a MIPS machine.

    ministub.py PROGRAM PORTFILE

Interprets the integer instructions of PROGRAM (tests/gdb/bt.c) from main on
and talks GDB's remote protocol on a free local port, which it writes to
PORTFILE.  It describes the registers as the stub of the iris emulator does,
so that GDB sees the same target.  The program is not linked with anything:
the only library function that is called before the breakpoint, memset, is
done here.  One connection, then it exits.
"""
import os
import socket
import struct
import sys

M64 = (1 << 64) - 1
SP = 0x7fff8000


def sext(v, bits):
    v &= (1 << bits) - 1
    return (v - (1 << bits) if v >> (bits - 1) else v) & M64


def signed(v):
    return v - (1 << 64) if v >> 63 else v


class Machine:
    def __init__(self, path):
        self.pages = {}
        self.breakpoints = set()
        elf = open(path, "rb").read()
        assert elf[:6] == b"\x7fELF\x01\x02", "not a big-endian ELF32 file"
        phoff, shoff = struct.unpack(">II", elf[28:36])
        phsize, phnum, shsize, shnum, shstr = struct.unpack(">5H", elf[42:52])
        for i in range(phnum):
            kind, off, va, _, size = struct.unpack_from(">5I", elf, phoff + i * phsize)
            if kind == 1:
                self.write(va, elf[off:off + size])
        sections = [struct.unpack_from(">10I", elf, shoff + i * shsize)
                    for i in range(shnum)]

        def string(table, offset):
            start = table[4] + offset
            return elf[start:elf.index(b"\0", start)].decode()
        self.stubs = range(0)
        for s in sections:
            if string(sections[shstr], s[0]) == ".MIPS.stubs":
                self.stubs = range(s[3], s[3] + s[5])
            if s[1] == 2:
                for off in range(s[4], s[4] + s[5], 16):
                    name, value = struct.unpack_from(">II", elf, off)
                    if string(sections[s[6]], name) == "main":
                        self.pc = value
        self.r = [0] * 32
        self.r[25], self.r[29] = self.pc, SP
        self.hi = self.lo = 0

    def read(self, addr, n):
        out = bytearray()
        for a in range(addr, addr + n):
            page = self.pages.get(a >> 12)
            out.append(page[a & 4095] if page else 0)
        return bytes(out)

    def write(self, addr, data):
        for i, byte in enumerate(data):
            a = addr + i
            self.pages.setdefault(a >> 12, bytearray(4096))[a & 4095] = byte

    def step(self):
        """One instruction, a branch together with its delay slot."""
        if self.pc in self.stubs:               # memset (s, c, n)
            dest = self.r[4] & 0xffffffff
            self.write(dest, bytes([self.r[5] & 255]) * self.r[6])
            self.r[2], self.pc = self.r[4], self.r[31] & 0xffffffff
            return
        target = self.execute(self.pc)
        if target is None:
            self.pc += 4
        else:
            if target != "annul":
                assert self.execute(self.pc + 4) is None
            self.pc = self.pc + 8 if target in ("next", "annul") else target

    def execute(self, pc):
        r = self.r
        w, = struct.unpack(">I", self.read(pc, 4))
        op, rs, rt, rd, sa, fn = (w >> 26, w >> 21 & 31, w >> 16 & 31,
                                  w >> 11 & 31, w >> 6 & 31, w & 63)
        a, b, imm, uimm = r[rs], r[rt], signed(sext(w, 16)), w & 0xffff
        branch = pc + 4 + imm * 4
        jump = result = None
        dest = rd if op == 0 else rt
        if op == 0:
            result = {
                0x00: lambda: sext(b << sa, 32),
                0x02: lambda: sext((b & 0xffffffff) >> sa, 32),
                0x03: lambda: sext(signed(sext(b, 32)) >> sa, 32),
                0x04: lambda: sext(b << (a & 31), 32),
                0x06: lambda: sext((b & 0xffffffff) >> (a & 31), 32),
                0x07: lambda: sext(signed(sext(b, 32)) >> (a & 31), 32),
                0x10: lambda: self.hi, 0x12: lambda: self.lo,
                0x21: lambda: sext(a + b, 32), 0x23: lambda: sext(a - b, 32),
                0x24: lambda: a & b, 0x25: lambda: a | b, 0x26: lambda: a ^ b,
                0x27: lambda: ~(a | b) & M64,
                0x2a: lambda: int(signed(a) < signed(b)), 0x2b: lambda: int(a < b),
                0x2d: lambda: (a + b) & M64, 0x2f: lambda: (a - b) & M64,
                0x38: lambda: b << sa & M64, 0x3a: lambda: b >> sa,
                0x3b: lambda: signed(b) >> sa & M64,
                0x3c: lambda: b << sa + 32 & M64, 0x3e: lambda: b >> sa + 32,
                0x3f: lambda: signed(b) >> sa + 32 & M64,
            }.get(fn, lambda: None)()
            if fn in (8, 9):                    # jr, jalr
                jump = a & 0xffffffff
                result = pc + 8 if fn == 9 else None
            elif fn == 0x0f:                    # sync
                pass
            elif fn == 0x11:                    # mthi, mtlo
                self.hi = a
            elif fn == 0x13:
                self.lo = a
            elif fn in (0x18, 0x19):            # mult, multu
                cut = (lambda v: signed(sext(v, 32))) if fn == 0x18 else (lambda v: v & 0xffffffff)
                product = cut(a) * cut(b)
                self.lo, self.hi = sext(product, 32), sext(product >> 32, 32)
            elif result is None:
                raise NotImplementedError("%#x: %#010x" % (pc, w))
        elif op == 1 and rt in (0, 1, 16, 17):  # bltz, bgez, bltzal, bal
            taken = (signed(a) >= 0) == bool(rt & 1)
            jump = branch if taken else "next"
            dest, result = 31, pc + 8 if rt & 16 else None
        elif op in (2, 3):                      # j, jal
            jump = (pc + 4 & 0xf0000000) | (w & 0x3ffffff) << 2
            dest, result = 31, pc + 8 if op == 3 else None
        elif op & 0x2c == 4 and op < 0x18:      # beq, bne, blez, bgtz (l)
            taken = [a == b, a != b, signed(a) <= 0, signed(a) > 0][op & 3]
            jump = branch if taken else "annul" if op & 16 else "next"
        elif op in (0x20, 0x21, 0x23, 0x24, 0x25, 0x27, 0x37):  # loads
            size = {0: 1, 1: 2, 3: 4, 7: 8}[op & 3 if op < 0x30 else 7]
            v = int.from_bytes(self.read(a + imm & 0xffffffff, size), "big")
            result = v if op & 4 else sext(v, size * 8)
        elif op in (0x28, 0x29, 0x2b, 0x3f):    # sb, sh, sw, sd
            size = {0x28: 1, 0x29: 2, 0x2b: 4, 0x3f: 8}[op]
            self.write(a + imm & 0xffffffff, (b & (1 << size * 8) - 1).to_bytes(size, "big"))
        else:
            result = {
                0x09: lambda: sext(a + imm, 32), 0x19: lambda: a + imm & M64,
                0x0a: lambda: int(signed(a) < imm), 0x0b: lambda: int(a < imm & M64),
                0x0c: lambda: a & uimm, 0x0d: lambda: a | uimm, 0x0e: lambda: a ^ uimm,
                0x0f: lambda: sext(uimm << 16, 32),
            }.get(op, lambda: None)()
            if result is None:
                raise NotImplementedError("%#x: %#010x" % (pc, w))
        if result is not None and dest:
            r[dest] = result
        return jump

    def registers(self):
        return self.r + [0, self.lo, self.hi, 0, 0, self.pc] + [0] * 34


def description():
    def regs(names, first, kind=""):
        return "".join('<reg name="%s" bitsize="64" regnum="%d"%s/>' % (n, first + i, kind)
                       for i, n in enumerate(names))
    double = ' type="ieee_double"'
    return ('<?xml version="1.0"?><!DOCTYPE target SYSTEM "gdb-target.dtd">'
            '<target version="1.0"><feature name="org.gnu.gdb.mips.cpu">'
            + regs(["r%d" % i for i in range(32)], 0) + regs(["lo", "hi"], 33) + regs(["pc"], 37)
            + '</feature><feature name="org.gnu.gdb.mips.cp0">'
            + regs(["status"], 32) + regs(["badvaddr", "cause"], 35)
            + '</feature><feature name="org.gnu.gdb.mips.fpu">'
            + regs(["f%d" % i for i in range(32)], 38, double) + regs(["fcsr", "fir"], 70)
            + "</feature></target>").encode()


def serve(machine, conn):
    stream = conn.makefile("rb")

    def send(data):
        data = data if isinstance(data, bytes) else data.encode()
        conn.sendall(b"$" + data + b"#%02x" % (sum(data) & 255))

    while True:
        c = stream.read(1)
        if not c:
            return
        if c != b"$":
            continue
        packet = b""
        while (c := stream.read(1)) != b"#":
            packet += c
        stream.read(2)
        conn.sendall(b"+")
        p = packet.decode("latin-1")
        if p.startswith("qSupported"):
            send("PacketSize=4000;qXfer:features:read+")
        elif p.startswith("qXfer:features:read:target.xml:"):
            off, size = (int(x, 16) for x in p.rsplit(":", 1)[1].split(","))
            part = description()[off:off + size]
            send((b"m" if part else b"l") + part)
        elif p == "?":
            send("S05")
        elif p == "g":
            send(b"".join(b"%016x" % v for v in machine.registers()))
        elif p[0] == "p":
            values = machine.registers()
            n = int(p[1:], 16)
            send("%016x" % values[n] if n < len(values) else "E01")
        elif p[0] == "m":
            addr, size = (int(x, 16) for x in p[1:].split(","))
            send(machine.read(addr & 0xffffffff, size).hex())
        elif p[:2] in ("Z0", "z0"):
            addr = int(p.split(",")[1], 16) & 0xffffffff
            (machine.breakpoints.add if p[0] == "Z" else machine.breakpoints.discard)(addr)
            send("OK")
        elif p == "s":
            machine.step()
            send("S05")
        elif p == "c":
            for _ in range(10 ** 6):
                machine.step()
                if machine.pc in machine.breakpoints:
                    break
            send("S05")
        elif p[0] in "HD":
            send("OK")
            if p[0] == "D":
                return
        elif p == "k":
            return
        else:
            send("")


def main():
    machine = Machine(sys.argv[1])
    server = socket.create_server(("127.0.0.1", 0))
    server.settimeout(60)
    with open(sys.argv[2] + ".part", "w") as f:
        f.write("%d\n" % server.getsockname()[1])
    os.rename(sys.argv[2] + ".part", sys.argv[2])
    conn, _ = server.accept()
    conn.settimeout(60)
    serve(machine, conn)


main()

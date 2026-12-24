# Documentation

| Document | What it covers |
| --- | --- |
| [compiler-tuning.md](compiler-tuning.md) | Which GCC flags make IRIX code fast on the R5000 and R10000, measured on real O2s. Also covers what does not help, what breaks results, PGO, and correctness traps (`lwxc1`, the C dialect). |
| [benchmark-results.md](benchmark-results.md) | The data behind it: machines, programs, method, every tuning round, the GCC 9.2 comparison, and the sources. |
| [toolchain-improvements.md](toolchain-improvements.md) | Claims about GCC on IRIX checked by tests: large GOTs, thread-local storage, debuggers. What was broken, how it was fixed, what is still open. |

For installing, building and testing the toolchain itself, see the
[top-level README](../README.md).

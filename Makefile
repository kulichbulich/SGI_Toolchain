# SGI_Toolchain -- GCC 16.2.0 + binutils 2.23.2 cross toolchain for IRIX 6.5.
#
#   make             build the toolchain into tmp/install/<name>
#   make check       host-side checks; IRIX test binaries go to tmp/check
#   make package     deploy/<name>-linux-<arch>.tar.xz + .deb, then re-check
#                    the unpacked tarball from a different directory
#   make PREFIX=/opt/irix-gcc-n32
#                    build into PREFIX instead of tmp/install (the result is
#                    relocatable anyway, so moving the directory also works)
#   make clean       remove build trees and stamps, keep downloads and installs
#   make distclean   remove everything under tmp/
#
# Variables: JOBS (parallel jobs, default 8), CONFIG, WORK, PREFIX.

CONFIG ?= config-irix65-n32.inc
JOBS   ?= 8
WORK   ?= $(CURDIR)/tmp
PKG_NAME := $(shell sed -n 's/^PKG_NAME=//p' $(CONFIG))
PREFIX ?= $(WORK)/install/$(PKG_NAME)

export JOBS WORK PREFIX

.PHONY: all build check package clean distclean

all: build

build:
	bash build-cross-irix-gcc.sh $(CONFIG)

check:
	bash scripts/check.sh $(PREFIX) $(WORK)/check

package:
	bash scripts/package.sh $(CONFIG)

# chmod: an old staged sysroot may contain read-only directories.
clean:
	if test -d $(WORK)/pkg; then chmod -R u+w $(WORK)/pkg; fi
	rm -rf $(WORK)/src $(WORK)/build $(WORK)/stamps $(WORK)/pkg $(WORK)/check $(WORK)/check-package \
	       $(WORK)/check.mips4 $(WORK)/check-package.mips4

distclean:
	if test -d $(WORK); then chmod -R u+w $(WORK); fi
	rm -rf $(WORK)

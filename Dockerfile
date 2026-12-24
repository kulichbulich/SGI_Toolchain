# Reproducible build in a clean Ubuntu 22.04 (glibc 2.35), so the resulting
# package runs on older distributions than the one it was built on.
#
#   docker build -t sgi-toolchain .
#   docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/src" -w /src sgi-toolchain \
#       sh -c 'make && make package'
#
# The repository (with the git-lfs sysroot pulled) is mounted, not copied:
# downloads, build trees and deploy/ stay on the host.
FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential bison flex texinfo file wget ca-certificates \
        xz-utils bzip2 gzip patch zlib1g-dev dpkg-dev \
        libexpat1-dev libncurses-dev python3-minimal \
    && rm -rf /var/lib/apt/lists/*

CMD ["bash"]

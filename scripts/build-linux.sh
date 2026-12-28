#!/usr/bin/env bash
# Builds the Linux program for releases, for this machine's processor. Usage: scripts/build-linux.sh OUT
# An older Debian is used on purpose: a program built there also starts on newer systems.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); out=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
name=ciforge-build-$$; trap 'docker rm -f $name >/dev/null 2>&1 || true' EXIT
docker run --name $name -v "$here:/src:ro" debian:12 bash -euo pipefail -c '
  apt-get update -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl ca-certificates git clang-16 lld-16 > /dev/null
  ln -s /usr/bin/clang-16 /usr/local/bin/clang
  # packed relocations would need glibc 2.36
  real=$(readlink -f /usr/bin/ld.lld-16)
  printf "#!/bin/sh\nexec -a ld.lld %s \"\$@\" --pack-dyn-relocs=none -z nopack-relative-relocs\n" "$real" | sed "1s/sh/bash/" > /usr/local/bin/ld.lld
  chmod +x /usr/local/bin/ld.lld
  ln -sf /usr/local/bin/ld.lld /usr/bin/ld.lld
  rm -f /usr/lib/llvm-16/bin/ld.lld; ln -s /usr/local/bin/ld.lld /usr/lib/llvm-16/bin/ld.lld
  curl -fsSL https://blood-lang.org/install.sh | sh -s -- --version 0.0.25
  export PATH=$HOME/.blood/bin:$PATH
  mkdir /b; cd /src; cp -r *.blood package.lock /b; cd /b
  blood pkg fetch
  blood build ciforge.main -o /ciforge
  /ciforge --version
  ! grep -qa GLIBC_ABI_DT_RELR /ciforge'
docker cp -q $name:/ciforge "$out"

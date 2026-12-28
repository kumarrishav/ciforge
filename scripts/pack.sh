#!/usr/bin/env bash
# Packs a built program for a release. Usage: scripts/pack.sh PROGRAM NAME OUTDIR
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); mkdir -p "$3"; out=$(cd "$3" && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
cp "$1" "$t/ciforge"; cp "$here/LICENSE" "$t/"; chmod 755 "$t/ciforge"
COPYFILE_DISABLE=1 tar --no-xattrs -czf "$out/$2.tar.gz" -C "$t" ciforge LICENSE
cd "$out"
if command -v sha256sum >/dev/null; then sha256sum "$2.tar.gz"; else shasum -a 256 "$2.tar.gz"; fi > "$2.tar.gz.sha256"

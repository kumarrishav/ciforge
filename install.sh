#!/bin/sh
# Installs ciforge from its GitHub releases.
#   CIFORGE_VERSION=0.1.0   a certain version instead of the latest
#   CIFORGE_DIR=DIR         where to put it (default: /usr/local/bin if you may write there, else ~/.local/bin)
set -eu
die() { echo "ciforge install: $*" >&2; exit 1; }

# everything is in a function, so that a download that breaks off runs nothing
main() {
  case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) name=ciforge-linux-x64;;
    Linux-aarch64|Linux-arm64) name=ciforge-linux-arm64;;
    Darwin-arm64) name=ciforge-macos-arm64;;
    *) die "there is no download for $(uname -s) on $(uname -m)";;
  esac
  base=https://github.com/kumarrishav/ciforge/releases
  if [ -n "${CIFORGE_VERSION:-}" ]; then base=$base/download/v${CIFORGE_VERSION#v}; else base=$base/latest/download; fi
  base=${CIFORGE_URL:-$base}
  dir=${CIFORGE_DIR:-}
  if [ -z "$dir" ]; then if [ -w /usr/local/bin ]; then dir=/usr/local/bin; else dir=$HOME/.local/bin; fi; fi

  t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
  for f in "$name.tar.gz" "$name.tar.gz.sha256"; do
    curl -fsSL --retry 3 -o "$t/$f" "$base/$f" || die "can't download $base/$f"
  done
  cd "$t"
  if command -v sha256sum >/dev/null; then sha256sum -c "$name.tar.gz.sha256" >/dev/null 2>&1; else shasum -a 256 -c "$name.tar.gz.sha256" >/dev/null 2>&1; fi ||
    die "the download is damaged; try again"
  tar -xzf "$name.tar.gz" ciforge
  v=$(./ciforge --version 2>&1) || die "it doesn't run on this system. It needs macOS 15, or Linux with glibc 2.34 (Ubuntu 22.04, Debian 12) or newer:
$v"
  mkdir -p "$dir"
  # moved into place in one step, also while an older ciforge is running
  cp ciforge "$dir/.ciforge.$$" && mv -f "$dir/.ciforge.$$" "$dir/ciforge" || die "can't write to $dir; set CIFORGE_DIR"
  echo "installed $v in $dir"
  case ":$PATH:" in
    *":$dir:"*) ;;
    *) if [ -n "${GITHUB_PATH:-}" ]; then echo "$dir" >> "$GITHUB_PATH"; else echo "add it to your PATH: export PATH=\"$dir:\$PATH\""; fi;;
  esac
}
main

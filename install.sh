#!/bin/sh
# POP (Proof of Privacy) miner installer.
#
#   curl -fsSL https://zac-williamson.github.io/pop-site/install.sh | sh                # pop-grind, the native CPU miner
#   curl -fsSL https://zac-williamson.github.io/pop-site/install.sh | sh -s -- --cli    # and the pop CLI for scripts and AI agents
#
# Everything goes into ~/.pop (or $POP_HOME): bin/pop-grind, and with --cli miner/<version>/ and bin/pop. Each
# download is checked against the SHA-256 sums written into this script. Nothing needs root, and nothing outside
# ~/.pop changes: the script prints the line that puts ~/.pop/bin on your PATH.
set -eu

POP_VERSION='0.5.0'   # the pop CLI
GRIND_VERSION='0.5.0' # pop-grind
BASE_URL="${POP_BASE_URL:-https://zac-williamson.github.io/pop-site}"
CHECK='0x14eba4a6812abf48958b01c15105f640' # pop-grind check: ticket(seed 1, nonce 2)
CLI_FILE="pop-cli-${POP_VERSION}.tgz"
# sha256 and name of every file this script may download
SUMS='9b35b47cc2788b5f9514fa8babf75e4568bfba5fa74acaf3eefb13cfbdfcdf1a  pop-grind-linux-x64
0edc758b86d1958e01d1cf5efb02a3c006fc71138aa935bcf29d0130f3d3d51f  pop-grind-linux-arm64
8d12a22906d41f99e60e870a360ad2df462470ef3ea66380ce021e2f1d1781bd  pop-grind-darwin-arm64
c2b9bed22129d1d1f253e84673ad4706b89793e22407f340b3ad2baf06948913  pop-grind-darwin-x64
d40ad7e004ff82f4e38808ba1a7c4071b5d7fe8f62b115df5e1f1b47e1fc49c5  pop-grind-win32-x64.exe
41e15616d723c3fa9dcbecb6f7dd1c6e63dda9811fb245d64e4abace3e0569bf  pop-cli-0.5.0.tgz'

usage() {
  cat <<EOF
POP miner installer (pop-grind $GRIND_VERSION, pop $POP_VERSION)

usage: curl -fsSL $BASE_URL/install.sh | sh -s -- [options]

  (no options)   install pop-grind, the native CPU miner, into ~/.pop/bin
  --cli          also install the pop CLI (needs Node.js 22 or newer with npm; about 700 MB of packages)
  --dir DIR      install into DIR instead of ~/.pop (or set POP_HOME)
  --force        reinstall even if this version is already installed
  --uninstall    remove pop-grind, pop and ~/.pop/miner; keeps your keys and wallet data
  -h, --help     this help

Then:  ~/.pop/bin/pop-grind serve     lets $BASE_URL/#/mine hash with every core
       ~/.pop/bin/pop init && ~/.pop/bin/pop mine --once     mines from the command line (--cli)
EOF
}

say() { printf 'pop-install: %s\n' "$*" >&2; }
die() {
  say "error: $*"
  exit 1
}

cli=0
force=0
uninstall=0
home="${POP_HOME:-${HOME:?HOME is not set}/.pop}"
while [ $# -gt 0 ]; do
  case "$1" in
    --cli) cli=1 ;;
    --force) force=1 ;;
    --uninstall) uninstall=1 ;;
    --dir)
      [ $# -ge 2 ] || die "--dir needs a directory"
      home="$2"
      shift
      ;;
    --dir=*) home="${1#--dir=}" ;;
    -h | --help)
      usage
      exit 0
      ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
  shift
done

if [ "$uninstall" = 1 ]; then
  rm -f "$home/bin/pop-grind" "$home/bin/pop-grind.exe" "$home/bin/pop"
  rm -rf "$home/miner"
  say "removed pop-grind, pop and $home/miner. Your keys and wallet data in $home/<network>/ are untouched."
  exit 0
fi

# ---- platform ----
os=$(uname -s)
arch=$(uname -m)
case "$os" in
  Linux) platform=linux ;;
  Darwin) platform=darwin ;;
  MINGW* | MSYS* | CYGWIN*) platform=win32 ;;
  *) die "no pop-grind build for $os: POP builds it for Linux, macOS and Windows" ;;
esac
case "$arch" in
  x86_64 | amd64) arch=x64 ;;
  aarch64 | arm64) arch=arm64 ;;
  *) die "no pop-grind build for $arch CPUs: POP builds it for x86-64 and arm64" ;;
esac
# A shell running under Rosetta reports x86_64 on Apple silicon: install the native arm64 build.
if [ "$platform" = darwin ] && [ "$arch" = x64 ] && [ "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" = 1 ]; then arch=arm64; fi
exe=''
if [ "$platform" = win32 ]; then
  [ "$arch" = x64 ] || die "no Windows arm64 build: use WSL2"
  exe='.exe'
  [ "$cli" = 0 ] || die "the pop CLI runs on Linux and macOS: on Windows, use WSL2"
fi
grind_file="pop-grind-${platform}-${arch}${exe}"

# ---- tools ----
if command -v curl >/dev/null 2>&1; then
  fetch() { curl -fsSL --retry 3 -o "$2" "$1"; }
elif command -v wget >/dev/null 2>&1; then
  fetch() { wget -q -O "$2" "$1"; }
else
  die "needs curl or wget"
fi
if command -v sha256sum >/dev/null 2>&1; then
  sha256() { sha256sum "$1" | cut -d' ' -f1; }
elif command -v shasum >/dev/null 2>&1; then
  sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
elif command -v openssl >/dev/null 2>&1; then
  sha256() { openssl dgst -sha256 -r "$1" | cut -d' ' -f1; }
else
  die "needs sha256sum, shasum or openssl to check the downloads"
fi
expected() { printf '%s\n' "$SUMS" | awk -v f="$1" '$2 == f { print $1 }'; }

# get <file> <destination>: download <BASE_URL>/dl/<file> and check its SHA-256 before moving it into place
get() {
  want=$(expected "$1")
  [ -n "$want" ] || die "$1 is not part of POP $POP_VERSION"
  say "downloading $BASE_URL/dl/$1"
  fetch "$BASE_URL/dl/$1" "$2.part" || {
    rm -f "$2.part"
    die "could not download $BASE_URL/dl/$1"
  }
  got=$(sha256 "$2.part")
  if [ "$got" != "$want" ]; then
    rm -f "$2.part"
    die "$1 has SHA-256 $got, expected $want: not installing it"
  fi
  mv -f "$2.part" "$2"
}

umask 077
mkdir -p "$home/bin"
chmod 700 "$home" 2>/dev/null || true

# ---- pop-grind ----
grind="$home/bin/pop-grind$exe"
if [ "$force" = 0 ] && [ -x "$grind" ] && [ "$("$grind" version 2>/dev/null || true)" = "pop-grind $GRIND_VERSION" ] && [ "$("$grind" check 2>/dev/null || true)" = "$CHECK" ]; then
  say "pop-grind $GRIND_VERSION is already installed: $grind"
else
  get "$grind_file" "$grind"
  chmod 755 "$grind"
  got=$("$grind" check 2>/dev/null || true)
  [ "$got" = "$CHECK" ] || die "the downloaded pop-grind does not run here (self-check printed '$got')"
  say "installed pop-grind $GRIND_VERSION: $grind"
fi

# ---- pop CLI ----
if [ "$cli" = 1 ]; then
  command -v node >/dev/null 2>&1 || die "the pop CLI needs Node.js 22 or newer: install it (https://nodejs.org), then run this again"
  command -v npm >/dev/null 2>&1 || die "the pop CLI needs npm, which comes with Node.js"
  major=$(node -p 'process.versions.node.split(".")[0]')
  [ "$major" -ge 22 ] 2>/dev/null || die "the pop CLI needs Node.js 22 or newer; this is $(node -v)"
  dest="$home/miner/$POP_VERSION"
  if [ "$force" = 0 ] && [ -x "$home/bin/pop" ] && "$home/bin/pop" version 2>/dev/null | grep -q "^pop $POP_VERSION "; then
    say "pop $POP_VERSION is already installed: $home/bin/pop"
  else
    tmp="$home/miner/.install-$$"
    rm -rf "$tmp"
    mkdir -p "$tmp"
    trap 'rm -rf "$tmp"' EXIT
    get "$CLI_FILE" "$tmp/$CLI_FILE"
    tar -xzf "$tmp/$CLI_FILE" -C "$tmp"
    rm -f "$tmp/$CLI_FILE"
    say "installing the CLI's packages with npm (about 700 MB; a few minutes)"
    (cd "$tmp/package" && npm install --omit=dev --ignore-scripts --no-audit --no-fund --update-notifier=false --loglevel=error >&2) || die "npm install failed"
    rm -rf "$dest"
    mv "$tmp/package" "$dest"
    rm -rf "$tmp"
    trap - EXIT
    ln -sf "../miner/$POP_VERSION/bin/pop.mjs" "$home/bin/pop"
    "$home/bin/pop" version >/dev/null 2>&1 || die "pop does not start: run $home/bin/pop version to see why"
    for old in "$home"/miner/*; do
      [ -d "$old" ] && [ "$old" != "$dest" ] && rm -rf "$old" && say "removed the old CLI in $old"
    done
    say "installed pop $POP_VERSION: $home/bin/pop"
  fi
fi

# ---- next steps ----
case ":$PATH:" in
  *":$home/bin:"*) ;;
  *)
    say "to run pop-grind$([ "$cli" = 1 ] && echo ' and pop') by name, add this line to your shell profile (~/.bashrc, ~/.zshrc):"
    printf '\n    export PATH="%s/bin:$PATH"\n\n' "$home" >&2
    ;;
esac
say "mine in the browser with every core: run '$grind serve', then open $BASE_URL/#/mine and choose 'Native miner'"
[ "$cli" = 1 ] && say "mine from the command line: '$home/bin/pop init', then '$home/bin/pop mine --once' (pop help, pop doctor)"
exit 0

#!/usr/bin/env bash
# Fixture tests for ./compat-check.sh, the read-only macOS and Omarchy check.
#
# Each scenario builds a throwaway machine (system root, home folder, PATH) in a
# temporary folder, runs the check against it and asserts its TSV records.
# The fixtures copy Omarchy's real on-disk formats: pacman's local database
# (desc and files), sync databases as tar archives, pacman.conf, the mirror
# list, the device-tree compatible list and mise's TOML config. They simulate
# a machine; they do not prove anything about a real Linux boot.
#
# Every scenario also proves the check stays read-only: package managers,
# version managers, network clients and sudo are replaced by tripwires that
# record any call, and the fixture tree must be byte-for-byte unchanged.
#
# Usage: tests/compat-check.test.sh
#        TEST_BASH=/path/to/bash tests/compat-check.test.sh   # another Bash, e.g. macOS's 3.2

# shellcheck disable=SC2088  # expected report text holds literal tildes
# shellcheck disable=SC2016  # stub scripts are written with their $ intact
# shellcheck disable=SC2015  # a && ok || bad pair: ok and bad never fail

set -uo pipefail

REPO="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
SCRIPT="$REPO/compat-check.sh"
MAP="$REPO/platforms/omarchy/packages.tsv"
TMP="$(mktemp -d)"
trap '[[ -n "${KEEP:-}" ]] || rm -rf "$TMP"' EXIT; [[ -n "${KEEP:-}" ]] && echo "fixtures kept in $TMP"
TAB=$'\t'

PASSED=0; FAILED=0
ok()  { PASSED=$((PASSED+1)); }
bad() { FAILED=$((FAILED+1)); printf '  FAIL [%s] %s\n' "$SCENARIO" "$*"; }

pin() { awk -v l="$1" '$1 == l { print $2 }' "$REPO/home/.tool-versions"; }
map_col() { awk -F'\t' -v d="$1" -v c="$2" '!/^#/ && $1 == d { print $c }' "$MAP"; }
map_rows() { awk -F'\t' -v t="$1" '!/^#/ && NF && $4 == t' "$MAP"; }

# ── Fixture builders ──────────────────────────────────────────────────────────

# The home folder carries a stand-in personal name so redaction can be checked.
fixture() {
  SCENARIO="$1"
  F="$TMP/$1"; ROOT="$F/root"; FHOME="$F/home/jdoe-private"
  STUBS="$F/stubs"; TRIP="$F/tripwires"
  mkdir -p "$ROOT/usr/bin" "$FHOME" "$STUBS" "$TRIP"
  CPATH="$ROOT/usr/bin"
  EXTRA_ENV=()
  local c
  for c in pacman pacman-conf yay paru makepkg mise asdf brew npm npx node git nix \
           darwin-rebuild omarchy omarchy-update omarchy-pkg-add sudo curl wget systemctl; do
    printf '#!/bin/sh\necho "%s $*" >> "%s/tripwire.log"\nexit 99\n' "$c" "$F" >"$TRIP/$c"
    chmod +x "$TRIP/$c"
  done
}

machine() {  # os machine pagesize
  printf '#!/bin/sh\ncase "$1" in -s) echo %s ;; -m) echo %s ;; *) echo %s ;; esac\n' "$1" "$2" "$1" >"$STUBS/uname"
  printf '#!/bin/sh\n[ "$1" = PAGESIZE ] && echo %s\n' "$3" >"$STUBS/getconf"
  : >"$STUBS/sysctl.values"
  printf '#!/bin/sh\n[ "$1" = -n ] || exit 1\nv=$(awk -v k="$2" '"'"'$1 == k { sub(/^[^ ]+ /, ""); print; f = 1 } END { exit !f }'"'"' "%s/sysctl.values") || { echo "sysctl: unknown oid $2" >&2; exit 1; }\necho "$v"\n' "$STUBS" >"$STUBS/sysctl"
  chmod +x "$STUBS/uname" "$STUBS/getconf" "$STUBS/sysctl"
}
sysctl_value() { printf '%s %s\n' "$1" "$2" >>"$STUBS/sysctl.values"; }
macos_version() { printf '#!/bin/sh\necho %s\n' "$1" >"$STUBS/sw_vers"; chmod +x "$STUBS/sw_vers"; }

executable() { mkdir -p "$(dirname "$1")"; printf '#!/bin/sh\nexit 0\n' >"$1"; chmod +x "$1"; }

# pacman's local database entry: name version [commands installed to /usr/bin]
pkg() {
  local name="$1" ver="$2"; shift 2
  local d="$ROOT/var/lib/pacman/local/$name-$ver"
  mkdir -p "$d"
  printf '%%NAME%%\n%s\n\n%%VERSION%%\n%s\n\n%%ARCH%%\naarch64\n\n' "$name" "$ver" >"$d/desc"
  { printf '%%FILES%%\nusr/\nusr/bin/\n'; local b; for b in "$@"; do printf 'usr/bin/%s\n' "$b"; done; printf '\n'; } >"$d/files"
  local b; for b in "$@"; do executable "$ROOT/usr/bin/$b"; done
}

# A sync database as pacman stores it: a compressed tar of <name>-<ver>/desc.
syncdb() {
  local repo="$1"; shift
  local work="$F/syncwork/$repo" entry
  mkdir -p "$work" "$ROOT/var/lib/pacman/sync"
  for entry in "$@"; do
    mkdir -p "$work/$entry"
    printf '%%FILENAME%%\n%s-aarch64.pkg.tar.zst\n\n%%NAME%%\n%s\n\n' "$entry" "${entry%-*-*}" >"$work/$entry/desc"
  done
  (cd "$work" && tar -czf "$ROOT/var/lib/pacman/sync/$repo.db" "$@")
}

# Omarchy's pacman.conf and mirror list for one channel (stable, rc or edge).
pacman_conf() {
  local pkgs="$1" mirror="${2:-$1}" host
  case "$mirror" in stable) host=arm-stable-mirror ;; rc) host=arm-rc-mirror ;; edge) host=arm-mirror ;; esac
  mkdir -p "$ROOT/etc/pacman.d"
  printf 'Server = https://%s.omarchy.org/$arch/$repo\n' "$host" >"$ROOT/etc/pacman.d/mirrorlist"
  cat >"$ROOT/etc/pacman.conf" <<EOF
[options]
HoldPkg = pacman glibc
Architecture = auto
SigLevel = Required DatabaseOptional

[omarchy]
SigLevel = Optional TrustAll
Server = https://pkgs.omarchy.org/$pkgs/\$arch

[core]
Include = /etc/pacman.d/mirrorlist

[extra]
Include = /etc/pacman.d/mirrorlist
EOF
}

device_tree() {  # NUL-separated compatible strings, as the kernel exposes them
  mkdir -p "$ROOT/proc/device-tree"
  printf '%s\0' "$@" >"$ROOT/proc/device-tree/compatible"
}
apple_m1_pro() { device_tree apple,j314s apple,t6000 apple,arm-platform; }

os_release() { mkdir -p "$ROOT/etc"; printf 'NAME="%s"\nPRETTY_NAME="%s"\nID=arch\n' "$1" "$1" >"$ROOT/etc/os-release"; }

# A current Omarchy install with every default package from the map present.
omarchy_current() {
  local pkg_name="${1:-omarchy}" settings="${2:-omarchy-settings}" ver="${3:-4.6.1-1}"
  os_release "Arch Linux ARM"
  pkg "$pkg_name" "$ver"
  pkg "$settings" "$ver"
  mkdir -p "$ROOT/usr/share/omarchy/bin"
  local decl cmd p
  while IFS="$TAB" read -r decl _ cmd _ p _; do
    p="${p%%|*}"
    if [[ "$cmd" == - ]]; then pkg "$p" 1.0-1; else pkg "$p" 1.0-1 "$cmd"; fi
  done < <(map_rows default)
  pkg mise-bin 2026.12.0-1 mise
  pkg hyprland 0.53.0-1 Hyprland
  pkg docker 1:29.1.0-1 docker
}

link_repo_files() {  # every home.nix link, pointing into the checkout as Home Manager makes it
  ln -s "$REPO" "$FHOME/.dotfiles"
  local rel src
  while IFS="$TAB" read -r rel src; do
    mkdir -p "$(dirname "$FHOME/$rel")"
    ln -s "$FHOME/.dotfiles/$src" "$FHOME/$rel"
  done < <(sed -n -E 's/^[[:space:]]*home\.file\."([^"]+)"\.source.*/\1/p' "$REPO/home.nix" |
    while IFS= read -r rel; do
      src="$(grep -A1 -F "home.file.\"$rel\".source" "$REPO/home.nix" | sed -n -E 's#.*\$\{dotfiles\}/([^"]+)".*#\1#p')"
      printf '%s\t%s\n' "$rel" "$src"
    done)
}

npm_global() {  # name version
  local d="$FHOME/.local/share/npm-global/lib/node_modules/$1"
  mkdir -p "$d"
  printf '{\n  "name": "%s",\n  "version": "%s"\n}\n' "$1" "$2" >"$d/package.json"
}

# ── Running and asserting ─────────────────────────────────────────────────────

snapshot() { (cd "$F" && find root home -print | LC_ALL=C sort; find root home -type f -exec cksum {} + | LC_ALL=C sort) | cksum; }

run_check() {
  local before after
  before="$(snapshot)"
  env -i HOME="$FHOME" PATH="$STUBS:$TRIP:/usr/bin:/bin" LC_ALL=C \
    COMPAT_ROOT="$ROOT" COMPAT_PATH="$CPATH" ${EXTRA_ENV[@]+"${EXTRA_ENV[@]}"} \
    "${TEST_BASH:-bash}" "${SCRIPT_UNDER_TEST:-$SCRIPT}" --tsv >"$F/out.tsv" 2>"$F/err.txt"
  EXIT=$?
  after="$(snapshot)"
  [[ "$before" == "$after" ]] && ok || bad "the fixture tree changed during the check"
  [[ ! -e "$F/tripwire.log" ]] && ok || bad "forbidden command ran: $(tr '\n' ';' <"$F/tripwire.log")"
  grep -q 'jdoe-private' "$F/out.tsv" && bad "output leaks the home folder's name" || ok
  grep -qF "$TMP" "$F/out.tsv" && bad "output leaks a private absolute path" || ok
}

# expect <section> <key> <status> [text the detail contains]
expect() {
  local line
  line="$(awk -F'\t' -v s="$1" -v k="$2" -v st="$3" '$1 == s && $2 == k && $3 == st' "$F/out.tsv" | head -n1)"
  if [[ -z "$line" ]]; then
    bad "expected $1/$2 = $3; got: $(awk -F'\t' -v s="$1" -v k="$2" '$1 == s && $2 == k { print $3 ": " $4 }' "$F/out.tsv" | tr '\n' '|')"
  elif [[ -n "${4:-}" && "$line" != *"$4"* ]]; then
    bad "expected $1/$2 detail to contain '$4'; got: $(cut -f4 <<<"$line")"
  else
    ok
  fi
}
expect_none() {  # section status: no record of this status in the section
  local n; n="$(awk -F'\t' -v s="$1" -v st="$2" '$1 == s && $3 == st' "$F/out.tsv" | wc -l | tr -d ' ')"
  [[ "$n" == 0 ]] && ok || bad "expected no $1 records with status $2, found $n: $(awk -F'\t' -v s="$1" -v st="$2" '$1 == s && $3 == st { print $2 }' "$F/out.tsv" | tr '\n' ' ')"
}
expect_exit() { [[ "$EXIT" == "$1" ]] && ok || bad "exit $EXIT, expected $1 ($(head -c 300 "$F/err.txt"))"; }

# ── Scenarios ─────────────────────────────────────────────────────────────────

# Existing Apple Silicon Mac: everything declared is installed and linked, with
# one stray jq in ~/.local/bin in front of Homebrew's.
fixture mac-existing
machine Darwin arm64 16384; macos_version 26.1
sysctl_value hw.optional.arm64 1; sysctl_value machdep.cpu.brand_string "Apple M1 Pro"
HB="$ROOT/opt/homebrew"
while IFS="$TAB" read -r decl kind cmd _; do
  short="${decl##*/}"
  case "$kind" in
    brew) mkdir -p "$HB/Cellar/$short/1.0/bin"
          if [[ "$cmd" != - ]]; then
            executable "$HB/Cellar/$short/1.0/bin/$cmd"; mkdir -p "$HB/bin"
            ln -s "../Cellar/$short/1.0/bin/$cmd" "$HB/bin/$cmd"
          fi ;;
    cask) mkdir -p "$HB/Caskroom/$short/1.0" ;;
    native) executable "$FHOME/.local/bin/$cmd" ;;
    npm) npm_global "$decl" 1.0.0; [[ "$cmd" != - ]] && executable "$FHOME/.local/share/npm-global/bin/$cmd" ;;
  esac
done < <(awk -F'\t' '!/^#/ && NF' "$MAP")
for lang in nodejs python golang java; do mkdir -p "$FHOME/.asdf/installs/$lang/$(pin "$lang")"; done
mkdir -p "$FHOME/.agents/skills/lavish"
link_repo_files
executable "$FHOME/.local/bin/jq"
CPATH="$FHOME/.local/bin:$FHOME/.local/share/npm-global/bin:$HB/bin:$ROOT/usr/bin"
run_check
expect_exit 0
expect Platform os ok "macOS 26.1"
expect Platform cpu ok "Apple Silicon (Apple M1 Pro)"
expect Platform page-size ok "16384"
expect Software asdf installed "Homebrew formula 1.0"
expect Software google-chrome installed "Homebrew cask"
expect Software native:claude installed "~/.local/bin"
expect Software gh-axi installed "npm 1.0.0"
expect Software skill:lavish installed
expect_none Software missing
expect_none Software unknown
expect Executables rg ok "/opt/homebrew/bin/rg (homebrew)"
expect Executables claude ok "(user-local)"
expect Executables pi ok "(npm)"
expect Executables jq conflict "~/.local/bin/jq (user-local) is not the owner"
expect Runtimes nodejs installed "$(pin nodejs) via asdf"
expect Runtimes java installed "$(pin java) via asdf"
expect Links "~/.config/nvim" ok "<dotfiles>"
expect Links "~/.claude/CLAUDE.md" ok
expect Links "~/.dotfiles" ok
expect_none Links conflict
expect Summary live-checks unverified

# Fresh Mac before bootstrap: nothing installed, nothing linked.
fixture mac-fresh
machine Darwin arm64 16384; macos_version 26.1
sysctl_value hw.optional.arm64 1; sysctl_value machdep.cpu.brand_string "Apple M1 Pro"
run_check
expect_exit 0
expect Software asdf missing "configuration.nix (brews)"
expect Software firefox missing "Caskroom"
expect Software native:agent missing "bootstrap.sh"
expect Software gh-axi missing "npm-globals.txt"
expect Runtimes nodejs missing "$(pin nodejs)"
expect Links "~/.config/nvim" missing
expect Links "~/.dotfiles" missing
expect_none Executables ok

# Intel Mac, and an Apple Silicon Mac whose shell runs under Rosetta.
fixture mac-intel
machine Darwin x86_64 4096; macos_version 15.7
sysctl_value machdep.cpu.brand_string "Intel(R) Core(TM) i7-9750H CPU @ 2.60GHz"
run_check
expect_exit 0
expect Platform cpu warn "Intel Mac"
expect Platform page-size ok "4096"

fixture mac-rosetta
machine Darwin x86_64 4096; macos_version 26.1
sysctl_value hw.optional.arm64 1; sysctl_value sysctl.proc_translated 1
sysctl_value machdep.cpu.brand_string "Apple M1 Pro"
run_check
expect Platform cpu warn "Rosetta"

# Fresh Omarchy 4.6.1 on the stable channel on an M1 Pro. omarchy-mac is
# installed, as on every current Apple Silicon install; that must not read as
# legacy. The sync databases are present but stale on purpose: nothing refreshes them.
fixture omarchy-stable-fresh
machine Linux aarch64 16384; apple_m1_pro
omarchy_current
pkg omarchy-mac 4.6.1-1; pkg omarchy-mac-boot 4.6.1-1
pacman_conf stable
add_entries=()
while IFS="$TAB" read -r _ _ _ _ p _; do add_entries+=("${p%%|*}-1.0-1"); done < <(map_rows add-pacman)
syncdb extra "${add_entries[@]}"
syncdb omarchy omarchy-4.6.1-1 omarchy-settings-4.6.1-1
CPATH="$FHOME/.local/bin:$ROOT/usr/bin"
run_check
expect_exit 0
expect Platform os ok "Arch Linux ARM"
expect Platform cpu ok "Apple Silicon (device tree: apple,j314s)"
expect Platform page-size ok "16384 bytes (16 KiB)"
expect Omarchy edition ok "current (package omarchy"
expect Omarchy version ok "4.6.1"
expect Omarchy channel ok "stable"
expect Omarchy omarchy-mac info "not decisive"
expect Omarchy package-index ok "not refreshed"
expect Software starship installed "package starship 1.0-1"
expect Software @earendil-works/pi-coding-agent installed "pi-coding-agent"
expect Software gh available "github-cli in [extra]"
expect Software native:claude available "claude-code in [extra]"
expect Software asdf alternative "mise-bin"
expect Software docker-desktop alternative "docker"
expect Software gh-axi missing
expect Software stripe-cli missing "not detected"
expect Software whimsical n/a
expect Software granola n/a
expect_none Software unknown
expect Executables rg ok "/usr/bin/rg (pacman:ripgrep)"
expect Executables pi ok "(pacman:pi-coding-agent)"
expect Runtimes nodejs missing "not in mise's installs"
expect Runtimes java missing "vendor build"
expect Links "~/.config/nvim" missing
expect Links "~/.baby-menu/extensions" n/a "Mac-only"
expect Links "~/.agents/AGENTS.md" missing

# Existing Omarchy on edge after some use: conflicts the dotfiles must not
# overwrite, and owners that must be told apart from intended wrappers.
fixture omarchy-edge-existing
machine Linux aarch64 16384; apple_m1_pro
omarchy_current omarchy-dev omarchy-settings-dev 4.7.0.r12.g1a2b3c4-1
pacman_conf edge
pkg github-cli 2.83.0-1 gh
pkg claude-code 2.1.0-1 claude
pkg openai-codex 0.80.0-1 codex
executable "$FHOME/.local/bin/claude"
executable "$FHOME/.local/state/omarchy/agent-accounts/bin/codex"
npm_global @earendil-works/pi-coding-agent 0.40.0
npm_global gh-axi 1.4.0
mkdir -p "$FHOME/.local/share/mise/installs/node/$(pin nodejs)"
mkdir -p "$ROOT/etc/mise/conf.d"
printf '[tools]\nnode = "lts"\nruby = "latest"\n' >"$ROOT/etc/mise/conf.d/omarchy-tools.toml"
mkdir -p "$FHOME/.config/nvim/lua"; printf 'require("config.lazy")\n' >"$FHOME/.config/nvim/init.lua"
mkdir -p "$FHOME/.agents" "$FHOME/.claude"
printf '# Personal rules\n' >"$FHOME/.agents/AGENTS.md"
ln -s "$FHOME/.agents/AGENTS.md" "$FHOME/.claude/CLAUDE.md"
mkdir -p "$FHOME/.local/share"; ln -s /usr/share/omarchy "$FHOME/.local/share/omarchy"
CPATH="$FHOME/.local/state/omarchy/agent-accounts/bin:$FHOME/.local/share/mise/shims:$FHOME/.local/bin:$ROOT/usr/bin:$FHOME/.local/share/npm-global/bin"
run_check
expect_exit 0
expect Omarchy edition ok "current"
expect Omarchy channel ok "edge"
expect Omarchy version ok "4.7.0.r12.g1a2b3c4"
expect Omarchy old-path info "upgrade to Omarchy 4"
expect Omarchy package-index unknown "no local sync database"
expect Software gh installed "github-cli 2.83.0-1"
expect Software @earendil-works/pi-coding-agent warn "second copy"
expect Software gh-axi installed "npm 1.4.0"
expect Software tree unknown "no local package index"
expect Executables claude conflict "~/.local/bin/claude (user-local) is not the owner"
expect Executables codex ok "in front of the real CLI (pacman:openai-codex)"
expect Executables gh ok "(pacman:github-cli)"
expect Runtimes nodejs installed "via mise (node)"
expect Runtimes nodejs conflict "node = \"lts\""
expect Links "~/.config/nvim" conflict "unmanaged folder"
expect Links "~/.claude/CLAUDE.md" info "~/.agents/AGENTS.md"
expect Links "~/.agents/AGENTS.md" info "shared agent rules"

# Stable package server but rc mirror list: a channel switch half done.
fixture omarchy-channel-mismatch
machine Linux aarch64 16384; apple_m1_pro
omarchy_current
pacman_conf stable rc
run_check
expect Omarchy channel warn "rc (mirror list) but stable"

# Legacy Omarchy Mac: its retired repositories, and omarchy-mac without the
# current omarchy package. Rebuilds must stop here, so the exit is 2.
fixture omarchy-mac-legacy
machine Linux aarch64 16384; apple_m1_pro
os_release "Arch Linux ARM"
pkg omarchy-mac 1.9.0-1
mkdir -p "$ROOT/etc"
cat >"$ROOT/etc/pacman.conf" <<'EOF'
[options]
Architecture = aarch64

[omarchy-aarch64]
Server = https://omarchy-mac-repo.example/$arch

[core]
Server = http://mirror.archlinuxarm.org/$arch/$repo

[aur]
Server = http://mirror.archlinuxarm.org/$arch/$repo
EOF
run_check
expect_exit 2
expect Omarchy edition legacy "[omarchy-aarch64]"
expect Omarchy edition legacy "retired [aur] mirror"
expect Omarchy omarchy-mac info "not decisive"

# A current package plus a leftover checkout of a personal fork: ambiguous,
# and the fork's owner must not be printed.
fixture omarchy-ambiguous-fork
machine Linux aarch64 16384; apple_m1_pro
omarchy_current
pacman_conf stable
mkdir -p "$FHOME/.local/share/omarchy/.git" "$FHOME/.local/share/omarchy/bin"
printf '[remote "origin"]\n\turl = git@github.com:jdoe-private/omarchy-mac.git\n' >"$FHOME/.local/share/omarchy/.git/config"
run_check
expect_exit 2
expect Omarchy edition ambiguous "<other-owner>/omarchy-mac"

# A pre-4 Omarchy checkout without the package.
fixture omarchy-pre4
machine Linux x86_64 4096
os_release "Arch Linux"
mkdir -p "$FHOME/.local/share/omarchy/.git"
printf '[remote "origin"]\n\turl = https://github.com/basecamp/omarchy.git\n' >"$FHOME/.local/share/omarchy/.git/config"
run_check
expect_exit 2
expect Omarchy edition legacy "pre-4 Omarchy checkout (basecamp/omarchy)"

# Plain Arch Linux: not Omarchy, so nothing past the platform is compared.
fixture linux-unknown
machine Linux x86_64 4096
os_release "Arch Linux"
pkg pacman 7.1.0-1 pacman
run_check
expect_exit 2
expect Platform cpu ok "x86_64"
expect Omarchy edition unknown "not supported"
expect Summary software skipped

# Current Omarchy on other hardware: a Snapdragon laptop, a generic ARM
# machine and an x86 PC must not pass for Apple Silicon.
fixture omarchy-snapdragon
machine Linux aarch64 4096; device_tree qcom,x1e80100-crd qcom,x1e80100
omarchy_current; pacman_conf stable
run_check
expect Platform cpu ok "Qualcomm"

fixture omarchy-generic-arm
machine Linux aarch64 4096
omarchy_current; pacman_conf stable
run_check
expect Platform cpu ok "ARM, not Apple (no Apple device tree)"

fixture omarchy-x86
machine Linux x86_64 4096
omarchy_current; pacman_conf stable
run_check
expect_exit 0
expect Platform cpu ok "x86_64"

# A device tree that contradicts the CPU is reported, not guessed.
fixture contradiction
machine Linux x86_64 4096; apple_m1_pro
omarchy_current; pacman_conf stable
run_check
expect Platform cpu unknown "device tree names apple"

# The map must cover every Mac declaration. A copy of the checkout with one
# new Homebrew formula shows the drift is reported, not hidden.
fixture map-drift
machine Darwin arm64 16384; macos_version 26.1; sysctl_value hw.optional.arm64 1
COPY="$F/checkout"
mkdir -p "$COPY/home" "$COPY/platforms/omarchy"
cp "$REPO/compat-check.sh" "$REPO/home.nix" "$COPY/"
cp "$REPO/home/npm-globals.txt" "$REPO/home/agent-skills.txt" "$REPO/home/.tool-versions" "$COPY/home/"
cp "$MAP" "$COPY/platforms/omarchy/"
sed 's/^\([[:space:]]*\)"jq"$/\1"jq"\n\1"newtool"/' "$REPO/configuration.nix" >"$COPY/configuration.nix"
SCRIPT_UNDER_TEST="$COPY/compat-check.sh" run_check
expect Software newtool unknown "no row in platforms/omarchy/packages.tsv"

# And on the real checkout, the map and the declarations agree both ways.
fixture map-in-sync
machine Darwin arm64 16384; macos_version 26.1; sysctl_value hw.optional.arm64 1
run_check
expect_none Software unknown

printf '%d passed, %d failed\n' "$PASSED" "$FAILED"
[[ $FAILED -eq 0 ]]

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

# shellcheck source=tests/fixtures.sh
source "$REPO/tests/fixtures.sh"

# ── Fixture builders ──────────────────────────────────────────────────────────

# The home folder carries a stand-in personal name so redaction can be checked.
fixture() {
  SCENARIO="$1"
  F="$TMP/$1"; ROOT="$F/root"; FHOME="$F/home/jdoe-private"
  STUBS="$F/stubs"; TRIP="$F/tripwires"
  mkdir -p "$ROOT/usr/bin" "$FHOME" "$STUBS" "$TRIP"
  CPATH="$ROOT/usr/bin"
  local c
  for c in pacman pacman-conf yay paru makepkg mise asdf brew npm npx node git nix \
           darwin-rebuild omarchy omarchy-update omarchy-pkg-add sudo curl wget systemctl; do
    printf '#!/bin/sh\necho "%s $*" >> "%s/tripwire.log"\nexit 99\n' "$c" "$F" >"$TRIP/$c"
    chmod +x "$TRIP/$c"
  done
}

# ── Running and asserting ─────────────────────────────────────────────────────

snapshot() { (cd "$F" && find root home -print | LC_ALL=C sort; find root home -type f -exec cksum {} + | LC_ALL=C sort) | cksum; }

run_check() {
  local before after
  before="$(snapshot)"
  env -i HOME="$FHOME" PATH="$STUBS:$TRIP:/usr/bin:/bin" LC_ALL=C \
    COMPAT_ROOT="$ROOT" COMPAT_PATH="$CPATH" \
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
while IFS="$TAB" read -r _ _ _ _ p _; do add_entries+=("${p%%|*}-1.0-1"); done < <(map_rows add-pacman; map_rows add-agent)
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
expect Software stripe-cli missing "mise stripe not installed"
expect Software postman missing "postman-bin not installed"
expect Software infinitary-labs/tap/infinitary@alpha missing "infinitary-alpha-bin not installed"
expect Software wezterm alternative "default terminal"
expect Software codex available "openai-codex in [extra]"
expect Software whimsical n/a
expect Software granola n/a
expect_none Software unknown
expect Executables rg ok "/usr/bin/rg (pacman:ripgrep)"
expect Executables pi ok "(pacman:pi-coding-agent)"
expect Runtimes nodejs missing "not in mise's installs"
expect Runtimes java missing "vendor build"
expect Links "~/.config/nvim" missing
expect Links "~/.baby-menu/extensions" n/a "Mac-only"
expect Links "~/.config/wezterm" n/a "Mac-only"
expect Links "~/.config/mise/conf.d/dotfiles.toml" missing
expect Links "~/.config/omarchy/hooks/post-update.d/dotfiles" missing
expect Links "~/.agents/AGENTS.md" missing
# Antigravity reads its global rules from ~/.gemini/AGENTS.md, the path home.nix
# links on the Mac, and from Omarchy's ~/.gemini/config/AGENTS.md. Neither is
# here, so the rules do not reach Antigravity and the row says so.
expect Links "~/.gemini/AGENTS.md" missing "~/.gemini/config/AGENTS.md, which Antigravity also reads, does not lead to home/AGENTS.md"
expect Links "~/.bashrc" missing "merges the personal settings"
expect Links "~/.config/ghostty" n/a "Ghostty is not installed"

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
mkdir -p "$FHOME/.gemini/config"; ln -s "$FHOME/.agents/AGENTS.md" "$FHOME/.gemini/config/AGENTS.md"
mkdir -p "$FHOME/.local/share"; ln -s /usr/share/omarchy "$FHOME/.local/share/omarchy"
# Git already carries the include rebuild.sh appends; Herdr's config has a
# value spread over two lines, which the line-based merge cannot place.
mkdir -p "$FHOME/.config/git" "$FHOME/.config/herdr"
cp "$REPO/tests/omarchy-defaults/git/config" "$FHOME/.config/git/config"
printf '\n# Shared delta settings from the dotfiles checkout (added by its ./rebuild.sh)\n[include]\n\tpath = ~/.dotfiles/home/.config/git/delta.gitconfig\n' >>"$FHOME/.config/git/config"
printf '[ui]\ntab_bar_right = [\n  { type = "zoom" },\n]\n' >"$FHOME/.config/herdr/config.toml"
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
expect Links "~/.config/nvim" missing "moves it to ~/.config/nvim-lazyvim"
expect Links "~/.claude/CLAUDE.md" info "~/.agents/AGENTS.md"
# Omarchy's link for Antigravity reaches the personal rules file, not home/AGENTS.md yet.
expect Links "~/.gemini/AGENTS.md" info "linked to ~/.agents/AGENTS.md; it reaches home/AGENTS.md once that does"
expect Links "~/.agents/AGENTS.md" missing "keeping a backup of any rules"
expect Links "~/.config/git/config" ok "includes home/.config/git/delta.gitconfig"
expect Links "~/.config/herdr" conflict "cannot be merged"

# Omarchy after setup, in an interactive terminal: `mise activate` puts each
# mise tool's install folder (through mise's "latest" link) on PATH, and
# mise's shims stay on it too. They are one copy of the tool, which the first
# real Omarchy run reported as shadowed, failing verify in every terminal.
fixture omarchy-mise-tools
machine Linux aarch64 16384; apple_m1_pro
omarchy_current; pacman_conf stable
MISE="$FHOME/.local/share/mise"
mise_tool stripe 1.56.3
mise_tool supabase 3.6.0
CPATH="$MISE/installs/stripe/latest:$MISE/installs/supabase/latest:$FHOME/.local/bin:$MISE/shims:$ROOT/usr/bin"
run_check
expect_exit 0
expect Software stripe-cli installed "mise stripe 1.56.3"
expect Executables stripe ok "~/.local/share/mise/installs/stripe/latest/stripe (mise), the same mise tool as ~/.local/share/mise/shims/stripe"
expect Executables supabase ok "~/.local/share/mise/installs/supabase/latest/supabase (mise), the same mise tool as ~/.local/share/mise/shims/supabase"
# A pacman package's stripe, and the supabase command of another mise tool
# (its npm package), are other copies: still shadowed, and the shim is not
# listed among them.
pkg stripe-cli 1.56.3-1 stripe
executable "$MISE/installs/npm-supabase/3.6.0/bin/supabase"
CPATH="$CPATH:$MISE/installs/npm-supabase/3.6.0/bin"
run_check
expect Executables stripe shadowed "installs/stripe/latest/stripe (mise) wins over /usr/bin/stripe (pacman:stripe-cli)"
expect Executables supabase shadowed "installs/supabase/latest/supabase (mise) wins over ~/.local/share/mise/installs/npm-supabase/3.6.0/bin/supabase (mise)"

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

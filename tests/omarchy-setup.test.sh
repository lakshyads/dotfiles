#!/usr/bin/env bash
# Fixture tests for the Omarchy setup: ./bootstrap.sh, ./rebuild.sh,
# ./update.sh and ./verify.sh on Linux, platforms/omarchy/ behind them, the
# post-update hook and the Infinitary alpha installer. The intent they test:
# Omarchy's own commands install what platforms/omarchy/packages.tsv asks
# for, the compat-check gate stops a legacy or ambiguous edition before any
# change, a second run and a dry run change nothing, and the Mac never reaches
# the Omarchy scripts. And, from the same plan's settings part: the personal
# settings are merged over Omarchy's own files (Ghostty, Claude Code, Herdr,
# Git, Bash), Omarchy's agent rules file and LazyVim folder give way to links
# into the checkout, each Omarchy file is backed up once before its first
# change, and the merges are made again on every rebuild.
#
# Each scenario builds a throwaway Omarchy 4.6.1 machine (tests/fixtures.sh)
# and runs the real scripts of this checkout with a PATH holding only
# recording stand-ins for every outside command (omarchy, pacman, yay, mise,
# npm, npx, sudo, makepkg, curl, git) and a short list of plain file tools.
# The stand-ins act like the real command on the fixture (a package lands in
# pacman's local database, mise fills its installs folder), so a later run sees
# their effect. They prove the scripts' calls and file changes, not what real
# Omarchy, pacman, mise or makepkg do on a real boot.
#
# Usage: tests/omarchy-setup.test.sh
#        TEST_BASH=/path/to/bash tests/omarchy-setup.test.sh

# shellcheck disable=SC2016  # stub scripts are written with their $ intact
# shellcheck disable=SC2015  # a && ok || bad pair: ok and bad never fail
# shellcheck disable=SC2088  # expected output holds literal tildes

set -uo pipefail

REPO="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
MAP="$REPO/platforms/omarchy/packages.tsv"
TMP="$(mktemp -d)"
trap '[[ -n "${KEEP:-}" ]] || rm -rf "$TMP"' EXIT; [[ -n "${KEEP:-}" ]] && echo "fixtures kept in $TMP"
TAB=$'\t'
TEST_BASH="${TEST_BASH:-$(command -v bash)}"
BUILDS_URL="https://downloads.getinfinitary.com/feeds/infinitary-builds.json"

PASSED=0; FAILED=0
ok()  { PASSED=$((PASSED+1)); }
bad() { FAILED=$((FAILED+1)); printf '  FAIL [%s] %s\n' "$SCENARIO" "$*"; }

# shellcheck source=tests/fixtures.sh
source "$REPO/tests/fixtures.sh"

# ── Stand-ins ─────────────────────────────────────────────────────────────────

# One script plays every outside command, by the name it is called under. It
# logs "<name> <args>" to $FIX_LOG (uname, getconf, node and omarchy sudo
# docker are read-only helpers and are not logged), then does to the fixture
# what the real command would. Anything it does not know fails with 99.
write_standin() {
  cat >"$1" <<'EOF'
#!/usr/bin/env bash
name="$(basename "$0")"
ROOT="$COMPAT_ROOT"
PREFIX="$HOME/.local/share/npm-global"
log() { printf '%s\n' "$*" >>"$FIX_LOG"; }
case "$name" in
  uname|getconf|node|curl|mise) ;;
  omarchy) [[ "$1 ${2:-}" == "sudo docker" ]] || log "$name $*" ;;
  *) log "$name $*" ;;
esac

map_cmd_of_pkg() {
  awk -F'\t' -v p="$1" '!/^#/ && NF { n = split($5, a, "|"); for (i = 1; i <= n; i++) if (a[i] == p && $3 != "-") { print $3; exit } }' "$FIX_MAP"
}
install_pkg() {
  local p="$1" cmd d
  cmd="$(map_cmd_of_pkg "$p")"
  d="$ROOT/var/lib/pacman/local/$p-1.0-1"; mkdir -p "$d"
  printf '%%NAME%%\n%s\n\n%%VERSION%%\n1.0-1\n\n' "$p" >"$d/desc"
  { printf '%%FILES%%\nusr/\nusr/bin/\n'; [[ -n "$cmd" ]] && printf 'usr/bin/%s\n' "$cmd"; printf '\n'; } >"$d/files"
  if [[ -n "$cmd" ]]; then printf '#!/bin/sh\nexit 0\n' >"$ROOT/usr/bin/$cmd"; chmod +x "$ROOT/usr/bin/$cmd"; fi
}

case "$name" in
  uname)
    case "${1:-}" in -m) echo "$FIX_MACHINE" ;; *) echo "$FIX_OS" ;; esac ;;
  getconf) echo 16384 ;;
  omarchy)
    case "$1 ${2:-}" in
      "pkg add") shift 2; for p in "$@"; do install_pkg "$p"; done ;;
      "pkg aur") shift 3; for p in "$@"; do install_pkg "$p"; done ;;
      "install ai")
        p="$(awk -F'\t' -v a="$4" '!/^#/ && $4 == "add-agent" && $3 == a { print $5; exit }' "$FIX_MAP")"
        [[ -n "$p" ]] || exit 1
        install_pkg "$p" ;;
      "default editor")
        mkdir -p "$HOME/.local/state/omarchy/defaults"; echo "$3" >"$HOME/.local/state/omarchy/defaults/editor" ;;
      "update ") ;;
      "apply pacman")  # --render edge <dir>: the edge channel's pacman.conf and mirror list
        [[ "$3 $4" == "--render edge" && -d "$5" ]] || exit 1
        printf '[omarchy]\nServer = https://pkgs.omarchy.org/edge/$arch\n\n[extra]\nInclude = /etc/pacman.d/mirrorlist\n' >"$5/pacman.conf"
        printf 'Server = https://arm-mirror.omarchy.org/$arch/$repo\n' >"$5/mirrorlist" ;;
      "sudo docker")  # as omarchy-sudo-docker: exit 0 while docker needs sudo
        if [[ "${3:-}" == --configured ]]; then
          awk -F: -v u="$USER" '$1 == "docker" { n = split($4, m, ","); for (i = 1; i <= n; i++) if (m[i] == u) f = 1 } END { exit !f }' "$ROOT/etc/group" && exit 1
        else
          [[ -n "$(find "$ROOT/var/run/docker.sock" -perm -u=w 2>/dev/null)" ]] && exit 1
        fi
        exit 0 ;;
      *) exit 99 ;;
    esac ;;
  pacman)
    case "$1" in
      -Q) for d in "$ROOT/var/lib/pacman/local/$2"-*; do
            [[ -d "$d" ]] && { printf '%s %s\n' "$2" "$(sed -n '/^%VERSION%$/{n;p;}' "$d/desc")"; exit 0; }
          done
          exit 1 ;;
      -Qu)  # what the edge channel has newer: the served edge-upgrades file
        [[ -s "$FIX_SERVE/edge-upgrades" ]] || exit 1
        cat "$FIX_SERVE/edge-upgrades" ;;
      *) exit 99 ;;
    esac ;;
  fakeroot) ;;
  mise)
    tilde='~'; log "mise $* (in ${PWD/#"$HOME"/$tilde})"
    [[ "$1" == install ]] || exit 99
    while read -r lang ver _; do
      case "$lang" in nodejs) lang=node ;; golang) lang=go ;; esac
      [[ -n "$lang" ]] && mkdir -p "$HOME/.local/share/mise/installs/$lang/$ver"
    done <"$PWD/.tool-versions"
    # mise's layout: the command in the version folder, a "latest" link to
    # that folder, and a shim of the same name.
    for tool in $(sed -n -E 's/^([a-z-]+)[[:space:]]*=[[:space:]]*"latest".*/\1/p' "$HOME/.config/mise/conf.d/dotfiles.toml"); do
      mkdir -p "$HOME/.local/share/mise/installs/$tool/1.0.0" "$HOME/.local/share/mise/shims"
      printf '#!/bin/sh\nexit 0\n' >"$HOME/.local/share/mise/installs/$tool/1.0.0/$tool"
      chmod +x "$HOME/.local/share/mise/installs/$tool/1.0.0/$tool"
      ln -sfn ./1.0.0 "$HOME/.local/share/mise/installs/$tool/latest"
      printf '#!/bin/sh\nexit 0\n' >"$HOME/.local/share/mise/shims/$tool"; chmod +x "$HOME/.local/share/mise/shims/$tool"
    done ;;
  npm)
    case "$1" in
      ls) echo '{}' ;;
      view) echo "${FIX_NPM_VERSION:-1.0.0}" ;;  # the registry's latest
      install)
        spec="${*: -1}"; rest="${spec:1}"; pkgname="${spec:0:1}${rest%@*}"; ver="${rest##*@}"
        [[ "$ver" == latest || "$rest" != *@* ]] && ver="${FIX_NPM_VERSION:-1.0.0}"
        mkdir -p "$PREFIX/lib/node_modules/$pkgname" "$PREFIX/bin"
        printf '{\n  "name": "%s",\n  "version": "%s"\n}\n' "$pkgname" "$ver" >"$PREFIX/lib/node_modules/$pkgname/package.json"
        cmd="$(awk -F'\t' -v d="$pkgname" '!/^#/ && $1 == d && $3 != "-" { print $3 }' "$FIX_MAP")"
        if [[ -n "$cmd" ]]; then printf '#!/bin/sh\nexit 0\n' >"$PREFIX/bin/$cmd"; chmod +x "$PREFIX/bin/$cmd"; fi ;;
      *) exit 99 ;;
    esac ;;
  node)  # only as npm-globals.sh's JSON filter: list the prefix instead
    for pj in "$PREFIX"/lib/node_modules/*/package.json "$PREFIX"/lib/node_modules/@*/*/package.json; do
      [[ -f "$pj" ]] || continue
      n="${pj#"$PREFIX/lib/node_modules/"}"; n="${n%/package.json}"
      printf '%s\t%s\n' "$n" "$(sed -n -E 's/.*"version": "([^"]+)".*/\1/p' "$pj")"
    done ;;
  npx)
    [[ "$1 $2" == "-y skills" ]] || exit 99
    case "$3" in
      add) s="$6"
           mkdir -p "$HOME/.agents/skills/$s" "$HOME/.claude/skills" "$HOME/.gemini/config/skills"
           printf -- '---\nname: %s\n---\n' "$s" >"$HOME/.agents/skills/$s/SKILL.md"
           ln -sfn "$HOME/.agents/skills/$s" "$HOME/.claude/skills/$s"
           ln -sfn "$HOME/.agents/skills/$s" "$HOME/.gemini/config/skills/$s" ;;
      update) ;;
      *) exit 99 ;;
    esac ;;
  curl)
    out=""; url=""
    while (( $# )); do case "$1" in -o) out="$2"; shift ;; https://*|http://*) url="$1" ;; esac; shift; done
    log "curl $url"
    f="$FIX_SERVE/${url#*://}"
    [[ -f "$f" ]] || exit 22
    if [[ -n "$out" ]]; then cat "$f" >"$out"; else cat "$f"; fi ;;
  makepkg)
    [[ -f PKGBUILD ]] || exit 1
    install_pkg "$(sed -n 's/^pkgname=//p' PKGBUILD)" ;;
  git)
    [[ "$1 $2" == "config --global" ]] || exit 99
    touch "$HOME/.gitconfig"
    if (( $# == 3 )); then awk -F= -v k="$3" '$1 == k { print substr($0, length(k) + 2); f = 1 } END { exit !f }' "$HOME/.gitconfig"
    else printf '%s=%s\n' "$3" "$4" >>"$HOME/.gitconfig"; fi ;;
  sudo|yay) exit 0 ;;
  *) exit 99 ;;
esac
EOF
  chmod +x "$1"
}

# Plain file tools the scripts may use from the real system; nothing else is
# on PATH, so an unexpected outside command fails instead of running.
TOOLS="$TMP/tools"
mkdir -p "$TOOLS"
for t in awk basename bsdtar cat chmod cksum cp cut date dirname echo env find grep head jq ln ls mkdir mktemp \
         mv readlink rm sed sha256sum shasum sort tail tar touch tr uniq wc xargs; do
  p="$(type -P "$t")" && ln -s "$p" "$TOOLS/$t"
done
ln -s "$TEST_BASH" "$TOOLS/bash"
command -v jq >/dev/null || { echo "jq is needed to run these tests" >&2; exit 1; }

STANDIN_NAMES="uname getconf omarchy pacman fakeroot yay mise npm node npx sudo makepkg curl git
               nix darwin-rebuild brew xcode-select sw_vers sysctl asdf claude agent"

fixture() {
  SCENARIO="$1"
  F="$TMP/$1"; ROOT="$F/root"; FHOME="$F/home/jdoe-private"
  STUBS="$F/stubs"; SERVE="$F/serve"
  mkdir -p "$ROOT/usr/bin" "$FHOME" "$STUBS" "$SERVE"
  write_standin "$STUBS/standin"
  local n; for n in $STANDIN_NAMES; do ln -s standin "$STUBS/$n"; done
  : >"$F/calls.log"
  OS=Linux; MACHINE=aarch64
  # An interactive Omarchy terminal's PATH: `mise activate` puts each active
  # mise tool's install folder first, and mise's shims stay on it as well.
  local tool activated=""
  for tool in $(map_rows add-mise | cut -f5); do
    activated="$activated$FHOME/.local/share/mise/installs/$tool/latest:"
  done
  CPATH="$activated$FHOME/.local/bin:$FHOME/.local/share/mise/shims:$FHOME/.local/share/npm-global/bin:$ROOT/usr/bin"
  CHECKOUT="$REPO"
}

# The machine this setup targets: Omarchy 4.6.1, stable, on an M1 Pro,
# with Omarchy's default packages and sync databases listing what can be added.
omarchy_fresh() {
  apple_m1_pro
  omarchy_current
  pacman_conf stable
  local entries=() p
  while IFS="$TAB" read -r _ _ _ _ p _; do entries+=("${p%%|*}-1.0-1"); done < <(map_rows add-pacman; map_rows add-agent)
  syncdb extra "${entries[@]}"
  syncdb omarchy omarchy-4.6.1-1 omarchy-settings-4.6.1-1
  # Omarchy links its own skills into each agent's folder; they must stay.
  mkdir -p "$FHOME/.agents/skills"
  ln -s /usr/share/omarchy/default/agents/skills/omarchy "$FHOME/.agents/skills/omarchy"
  omarchy_settings_files
  docker_access_state sudo
}

# publish_alpha <version> [recipe bytes] [sha override] [url override]: the
# builds file in Infinitary's published shape, and the arm64 Arch recipe.
publish_alpha() {
  local version="$1" body="${2:-}" sha="${3:-}" url="${4:-}"
  url="${url:-https://downloads.getinfinitary.com/releases/v$version/infinitary-alpha-bin-$version-arm64.PKGBUILD}"
  [[ -n "$body" ]] || body="$(printf 'pkgname=infinitary-alpha-bin\npkgver=%s\npkgrel=1\narch=(aarch64)\n' "${version//-/_}")"
  mkdir -p "$(dirname "$SERVE/${url#*://}")" "$(dirname "$SERVE/${BUILDS_URL#*://}")"
  printf '%s\n' "$body" >"$SERVE/${url#*://}"
  if [[ -z "$sha" ]]; then
    sha="$(if command -v sha256sum >/dev/null; then sha256sum; else shasum -a 256; fi <"$SERVE/${url#*://}" | cut -d' ' -f1)"
  fi
  cat >"$SERVE/${BUILDS_URL#*://}" <<EOF
{
  "schemaVersion": 1,
  "channels": {
    "stable": { "version": "0.8.18", "releaseUrl": "https://getinfinitary.com/alpha-downloads/", "systems": {} },
    "alpha": {
      "version": "$version",
      "releaseUrl": "https://getinfinitary.com/alpha-downloads/",
      "systems": {
        "linux": {
          "arm64": {
            "appimage": { "url": "https://downloads.getinfinitary.com/releases/v$version/infinitary-$version-linux-arm64.AppImage", "sha256": "$(printf '%064d' 1)" },
            "arch": { "url": "$url", "sha256": "$sha" }
          }
        }
      }
    }
  }
}
EOF
}

# ── Running and asserting ─────────────────────────────────────────────────────

# The files Omarchy owns under /usr/share/omarchy, which nothing may change.
omarchy_share() { (cd "$ROOT" && find usr/share/omarchy -print 2>/dev/null | LC_ALL=C sort; find usr/share/omarchy -type f -exec cksum {} + 2>/dev/null) | cksum; }
snapshot() { (cd "$F" && find root home -print | LC_ALL=C sort; find root home -type f -exec cksum {} + | LC_ALL=C sort; find root home -type l -exec readlink {} + | LC_ALL=C sort) | cksum; }
repo_state() { (cd "$REPO" && find . -path ./.git -prune -o -type f -print | LC_ALL=C sort | xargs cksum) | cksum; }

# run <command under the checkout> [args...]: stdin comes from $INPUT.
run() {
  : >"$F/calls.log"
  env -i HOME="$FHOME" USER=jdoe PATH="$STUBS:$TOOLS" LC_ALL=C TERM=dumb \
    COMPAT_ROOT="$ROOT" COMPAT_PATH="$CPATH" \
    FIX_LOG="$F/calls.log" FIX_MAP="$MAP" FIX_SERVE="$SERVE" FIX_OS="$OS" FIX_MACHINE="$MACHINE" \
    FIX_NPM_VERSION="${NPM_VERSION:-1.0.0}" \
    "$TEST_BASH" "$@" <<<"${INPUT:-}" >"$F/out.txt" 2>&1
  EXIT=$?
}

expect_exit() { [[ "$EXIT" == "$1" ]] && ok || bad "exit $EXIT, expected $1: $(tail -n 5 "$F/out.txt" | tr '\n' '|')"; }
expect_calls() {  # the exact call log, one call per argument
  local want; want="$(printf '%s\n' "$@")"
  [[ "$(cat "$F/calls.log")" == "$want" ]] && ok ||
    bad "calls differ:$(diff <(printf '%s\n' "$want") "$F/calls.log" | sed 's/^/    /' | tr '\n' '|')"
}
expect_no_calls() { [[ ! -s "$F/calls.log" ]] && ok || bad "expected no calls, got: $(tr '\n' ';' <"$F/calls.log")"; }
expect_out() { grep -qF -- "$1" "$F/out.txt" && ok || bad "output lacks '$1': $(tail -n 8 "$F/out.txt" | tr '\n' '|')"; }
expect_link() {  # path-under-home target
  [[ -L "$FHOME/$1" && "$(readlink "$FHOME/$1")" == "$2" ]] && ok || bad "~/$1 is not a link to $2"
}
# same <file> <file>: identical bytes. cmp is not in Arch's base install.
same() { [[ -f "$1" && -f "$2" && "$(cksum <"$1")" == "$(cksum <"$2")" ]]; }
# expect_backup <path-under-home> <Omarchy default it must equal>: the one
# backup of Omarchy's file, exactly as Omarchy shipped it.
expect_backup() {
  same "$FHOME/$1.omarchy-default" "$2" && ok || bad "~/$1.omarchy-default is not Omarchy's original"
}
expect_json() {  # path-under-home jq-filter expected-compact-output
  local got; got="$(jq -c "$2" "$FHOME/$1" 2>&1)"
  [[ "$got" == "$3" ]] && ok || bad "~/$1 $2 is $got, expected $3"
}
# toml_get <file> <table> <key>: the raw value of one key, as written.
toml_get() {
  awk -v t="$2" -v k="$3" '
    /^[ \t]*\[/ { cur = $0; sub(/^[ \t]*\[/, "", cur); sub(/\].*/, "", cur); next }
    cur == t && $0 ~ "^[ \t]*" k "[ \t]*=" { v = $0; sub(/^[^=]*=[ \t]*/, "", v); sub(/[ \t]+#.*/, "", v); print v; exit }
  ' "$1"
}
expect_toml() {  # path-under-home table key value
  local got; got="$(toml_get "$FHOME/$1" "$2" "$3")"
  [[ "$got" == "$4" ]] && ok || bad "~/$1 [$2] $3 is '$got', expected '$4'"
}

# What a fresh rebuild must call, worked out from packages.tsv and the lists.
fresh_rebuild_calls() {
  local pkgs=() p cmd e name
  while IFS="$TAB" read -r _ _ _ _ p _; do pkgs+=("${p%%|*}"); done < <(map_rows add-pacman)
  printf '%s\n' "omarchy pkg add ${pkgs[*]}"
  while IFS="$TAB" read -r _ _ cmd _; do printf 'omarchy install ai cli %s\n' "$cmd"; done < <(map_rows add-agent)
  printf '%s\n' "omarchy pkg aur add postman-bin" "omarchy default editor nvim" "mise install (in ~)"
  printf '%s\n' "npm ls -g --depth=0 --json"
  while IFS= read -r e; do
    name="$(sed -E 's/[[:space:]]*#.*//; s/[[:space:]]+$//' <<<"$e")"
    [[ -z "$name" || "$name" == @earendil-works/pi-coding-agent ]] && continue
    printf '%s\n' "npm install -g --no-fund --no-audit $name@latest" "npm ls -g --depth=0 --json"
  done <"$REPO/home/npm-globals.txt"
  printf '%s\n' "npx -y skills add kunchenguid/lavish-axi --skill lavish -g -a codex claude-code antigravity-cli -y"
  printf '%s\n' "pacman -Q infinitary-alpha-bin" "curl $BUILDS_URL" \
    "curl https://downloads.getinfinitary.com/releases/v$1/infinitary-alpha-bin-$1-arm64.PKGBUILD" \
    "makepkg -si --noconfirm"
}

# ── Scenarios ─────────────────────────────────────────────────────────────────

ALPHA=0.8.19-alpha.185
mapfile -t FRESH_CALLS < <(fresh_rebuild_calls "$ALPHA")

# Fresh Omarchy: a dry run lists every action and runs and writes nothing.
fixture rebuild-dry-run
omarchy_fresh; publish_alpha "$ALPHA"
before="$(snapshot)"
run "$CHECKOUT/rebuild.sh" --dry-run
expect_exit 0
expect_no_calls
[[ "$(snapshot)" == "$before" ]] && ok || bad "the dry run changed the fixture"
expect_out "would run: omarchy pkg add atuin"
expect_out "would run: omarchy install ai cli claude"
expect_out "would run: omarchy pkg aur add postman-bin"
expect_out "would run: omarchy default editor nvim"
expect_out "would link ~/.tool-versions to ~/.dotfiles/home/.tool-versions"
expect_out "would link ~/.dotfiles"
expect_out "Install Infinitary alpha"
expect_out "would move ~/.config/nvim to ~/.config/nvim-lazyvim and link it to ~/.dotfiles/home/.config/nvim"
expect_out "would replace Omarchy's empty ~/.agents/AGENTS.md with a link to ~/.dotfiles/home/AGENTS.md"
for f in "~/.claude/settings.json" "~/.config/herdr/config.toml" "~/.config/git/config" "~/.bashrc"; do
  expect_out "would merge the personal settings into $f"
done
expect_out "nothing was run or changed"

# Before any rebuild, verify fails on each Omarchy file still without the
# personal settings, and on Omarchy's own nvim folder and agent rules file.
run "$CHECKOUT/verify.sh"
expect_exit 1
for f in "~/.claude/settings.json" "~/.config/herdr" "~/.config/git/config" "~/.bashrc" "~/.config/nvim" "~/.agents/AGENTS.md"; do
  expect_out "✗  $f: missing"
done

# Fresh Omarchy: the full set of calls, in order, then every owned link, with
# a real file in the way moved aside and Omarchy's own skill link left alone,
# then each personal settings merge over Omarchy's own file.
fixture rebuild-fresh
omarchy_fresh; publish_alpha "$ALPHA"
mkdir -p "$FHOME/.claude"; printf '#!/bin/sh\necho mine\n' >"$FHOME/.claude/statusline-command.sh"
# Omarchy points Claude Code's rules at its shared file when it installs Claude,
# and Antigravity's at ~/.gemini/config/AGENTS.md (omarchy-agent-instructions).
ln -s "$FHOME/.agents/AGENTS.md" "$FHOME/.claude/CLAUDE.md"
mkdir -p "$FHOME/.gemini/config"; ln -s "$FHOME/.agents/AGENTS.md" "$FHOME/.gemini/config/AGENTS.md"
repo_before="$(repo_state)"
share_before="$(omarchy_share)"
run "$CHECKOUT/rebuild.sh"
expect_exit 0
expect_calls "${FRESH_CALLS[@]}"
grep -q 'pi-coding-agent' "$F/calls.log" && bad "Pi was installed from npm" || ok
expect_link .dotfiles "$REPO"
expect_link .tool-versions "$FHOME/.dotfiles/home/.tool-versions"
expect_link .config/mise/conf.d/dotfiles.toml "$FHOME/.dotfiles/platforms/omarchy/mise.toml"
expect_link .config/omarchy/hooks/post-update.d/dotfiles "$FHOME/.dotfiles/platforms/omarchy/post-update.sh"
expect_link .claude/statusline-command.sh "$FHOME/.dotfiles/home/.claude/statusline-command.sh"
for skill in smell commit-message pr-description architecture-plan; do
  for dir in .agents/skills .claude/skills .gemini/config/skills; do
    expect_link "$dir/$skill" "$FHOME/.dotfiles/home/skills/$skill"
  done
done
expect_link .agents/skills/omarchy /usr/share/omarchy/default/agents/skills/omarchy
backup="$(find "$FHOME/.claude" -name 'statusline-command.sh.backup-*' | head -n1)"
[[ -n "$backup" ]] && grep -q 'echo mine' "$backup" && ok || bad "the real status line file was not kept as a backup"
[[ "$(cat "$FHOME/.local/state/dotfiles/infinitary-alpha.sha256" 2>/dev/null)" == *" $ALPHA" ]] && ok || bad "installed alpha version not recorded"
[[ "$(repo_state)" == "$repo_before" ]] && ok || bad "the checkout changed"
[[ "$(omarchy_share)" == "$share_before" ]] && ok || bad "something under /usr/share/omarchy changed"

D="$REPO/tests/omarchy-defaults"
# Ghostty, installed by this run: Omarchy's config unchanged up to its end,
# then one line loading the shared settings, after Omarchy's theme include.
[[ "$(head -c "$(wc -c <"$D/ghostty/config")" "$FHOME/.config/ghostty/config" | cksum)" == "$(cksum <"$D/ghostty/config")" ]] && ok || bad "Omarchy's Ghostty settings changed"
[[ "$(tail -n 1 "$FHOME/.config/ghostty/config")" == 'config-file = ?"~/.dotfiles/home/.config/ghostty/shared.conf"' ]] && ok || bad "Ghostty does not load the shared settings last"
expect_backup .config/ghostty/config "$D/ghostty/config"
grep -q 'macos-titlebar-style\|toggle_quick_terminal\|cmd+d\|auto-update' "$REPO/home/.config/ghostty/shared.conf" && bad "a Mac-only Ghostty setting is in the shared file" || ok

# Claude Code: the repo's keys, Omarchy's theme, both sides' hooks, no update channel.
expect_json .claude/settings.json '.theme' '"custom:omarchy"'
expect_json .claude/settings.json '.model' '"opus"'
expect_json .claude/settings.json '.statusLine.command' '"bash ~/.claude/statusline-command.sh"'
expect_json .claude/settings.json 'has("autoUpdatesChannel")' 'false'
expect_json .claude/settings.json '[.hooks.SessionStart[].hooks[].command]' '["herdr integration hook claude session-start","gh-axi","chrome-devtools-axi","lavish-axi"]'
expect_json .claude/settings.json '[.hooks.Stop[].hooks[].command]' '["herdr integration hook claude stop"]'
[[ -f "$FHOME/.claude/settings.json" && ! -L "$FHOME/.claude/settings.json" ]] && ok || bad "~/.claude/settings.json is not a real file"
expect_backup .claude/settings.json "$D/claude-settings.json"

# Herdr: the repo's keys only, other tables merged, Omarchy's two kept values.
expect_toml .config/herdr/config.toml keys prefix '"ctrl+b"'
expect_toml .config/herdr/config.toml keys focus_pane_left '"prefix+h"'
grep -q 'ctrl+space\|resize_mode' "$FHOME/.config/herdr/config.toml" && bad "Omarchy's Herdr keys are still there" || ok
expect_toml .config/herdr/config.toml update version_check false
expect_toml .config/herdr/config.toml theme name '"terminal"'
expect_toml .config/herdr/config.toml theme auto_switch false
expect_toml .config/herdr/config.toml ui accent '"blue"'
expect_toml .config/herdr/config.toml ui show_agent_labels_on_pane_borders true
expect_toml .config/herdr/config.toml ui.toast delivery '"system"'
expect_toml .config/herdr/config.toml experimental pane_history true
expect_toml .config/herdr/config.toml "" onboarding false
expect_backup .config/herdr/config.toml "$D/herdr/config.toml"

# Git: Omarchy's settings and the include, read by real git; identity untouched.
real_git="$(type -P git)"
[[ "$(HOME="$FHOME" "$real_git" -C "$F" config --file "$FHOME/.config/git/config" --includes --get core.pager)" == delta ]] && ok || bad "git does not read delta as the pager through the include"
[[ "$(HOME="$FHOME" "$real_git" -C "$F" config --file "$FHOME/.config/git/config" --includes --get pull.rebase)" == true ]] && ok || bad "Omarchy's git settings were lost"
[[ ! -e "$FHOME/.gitconfig" ]] && ok || bad "rebuild wrote ~/.gitconfig"
expect_backup .config/git/config "$D/git/config"

# Bash: one source line at the end of Omarchy's ~/.bashrc, and the aliases
# generated from home.nix.
[[ "$(grep -c 'platforms/omarchy/bashrc' "$FHOME/.bashrc")" == 1 ]] && ok || bad "~/.bashrc does not have exactly one source line"
[[ "$(tail -n 1 "$FHOME/.bashrc")" == '[[ -r ~/.dotfiles/platforms/omarchy/bashrc ]] && source ~/.dotfiles/platforms/omarchy/bashrc' ]] && ok || bad "the source line is not last in ~/.bashrc"
expect_backup .bashrc "$D/bashrc"
grep -qxF "alias -- ll='eza -lah --git --icons'" "$FHOME/.local/state/dotfiles/aliases.bash" && ok || bad "home.nix's ll alias was not generated"
grep -qxF "alias -- reload='exec bash'" "$FHOME/.local/state/dotfiles/aliases.bash" && ok || bad "reload does not restart Bash"
# An interactive Bash started as a terminal starts it, without Omarchy's own
# rc (not in this fixture), gets the layer.
probe="$(env -i HOME="$FHOME" PATH="$TOOLS" TERM=dumb "$TEST_BASH" -i -c 'alias ll; alias gs; declare -F wtnew; echo "npm=$NPM_CONFIG_PREFIX"; echo "hooks=$CLAUDE_CODE_ENABLE_FUNCTION_HOOKS"; echo "starship=$STARSHIP_CONFIG"; echo "fzf=$FZF_CTRL_T_OPTS"; echo "path=$PATH"' 2>/dev/null)"
for want in "alias ll='eza -lah --git --icons'" "alias gs='git status'" "wtnew" "npm=$FHOME/.local/share/npm-global" "hooks=1" \
            "starship=$FHOME/.dotfiles/home/.config/starship.toml" "fzf=--preview 'bat -n --color=always --line-range :500 {}'"; do
  grep -qxF -- "$want" <<<"$probe" && ok || bad "interactive Bash lacks: $want (got: $(tr '\n' '|' <<<"$probe"))"
done
grep -q "^path=$FHOME/.local/share/npm-global/bin:" <<<"$probe" && ok || bad "the npm prefix is not first on PATH: $(grep '^path=' <<<"$probe")"

# Agent rules: Omarchy's header-only file replaced by a link, nothing to back up.
expect_link .agents/AGENTS.md "$FHOME/.dotfiles/home/AGENTS.md"
[[ -z "$(find "$FHOME/.agents" -maxdepth 1 -name 'AGENTS.md.*')" ]] && ok || bad "a header-only rules file was backed up"

# Neovim: Omarchy's LazyVim folder moved whole, the repo config linked.
expect_link .config/nvim "$FHOME/.dotfiles/home/.config/nvim"
[[ "$(cat "$FHOME/.config/nvim-lazyvim/init.lua")" == 'require("config.lazy")' ]] && ok || bad "LazyVim was not kept as ~/.config/nvim-lazyvim"

# The same machine, run again: nothing to call, nothing to change.
before="$(snapshot)"
run "$CHECKOUT/rebuild.sh"
expect_exit 0
expect_no_calls
[[ "$(snapshot)" == "$before" ]] && ok || bad "the second run changed the fixture"
expect_out "Nothing to do"

# verify after the complete setup passes, each merged file counted as merged.
run "$CHECKOUT/verify.sh"
expect_exit 0
expect_no_calls
expect_out "0 failed"
for f in "~/.config/ghostty" "~/.config/herdr" "~/.claude/settings.json" "~/.config/git/config" "~/.bashrc"; do
  expect_out "✓  $f: merged"
done
expect_out "✓  ~/.config/nvim: links into the checkout"
expect_out "✓  ~/.agents/AGENTS.md: links into the checkout"
# The first real Omarchy run warned that ~/.gemini/AGENTS.md, the Mac's path for
# Antigravity's rules, was missing, though Omarchy's own link for Antigravity
# already reached home/AGENTS.md. Antigravity reads both, so no warning.
grep -qF '~/.gemini/AGENTS.md' "$F/out.txt" && bad "verify still warns about ~/.gemini/AGENTS.md: $(grep -F '~/.gemini/AGENTS.md' "$F/out.txt")" || ok
# The first real Omarchy run showed a passing docker command row while docker,
# docker compose and supabase start were all denied the daemon's socket:
# Omarchy keeps the account out of the docker group until Sudoless Docker is
# turned on. This setup keeps docker behind sudo, so verify says so, and what
# supabase start needs, without a warning; then that a reboot is left once
# Sudoless Docker is on; then passes once docker works without sudo.
expect_out "→  docker: runs with sudo (Omarchy's default, kept here): sudo docker, sudo docker compose. supabase start needs Sudoless Docker: omarchy setup security sudoless docker, then reboot"
grep -qF '!  docker:' "$F/out.txt" && bad "verify warns that docker needs sudo, the way this setup keeps: $(grep -F '!  docker:' "$F/out.txt")" || ok
docker_access_state after-reboot
run "$CHECKOUT/verify.sh"
expect_exit 0
expect_no_calls
expect_out "!  docker: Sudoless Docker is on for your account; reboot to use docker without sudo"
docker_access_state direct
run "$CHECKOUT/verify.sh"
expect_exit 0
expect_no_calls
expect_out "✓  docker: runs without sudo (Sudoless Docker is on)"
grep -qF 'needs sudo' "$F/out.txt" && bad "verify still says docker needs sudo once it works without" || ok
docker_access_state sudo
# Claude Code's and Antigravity's rules links, which Omarchy made, now reach home/AGENTS.md.
run "$CHECKOUT/compat-check.sh" --tsv
expect_out "Links${TAB}~/.claude/CLAUDE.md${TAB}ok${TAB}links into the checkout (<dotfiles>/home/AGENTS.md)"
expect_out "Links${TAB}~/.gemini/AGENTS.md${TAB}ok${TAB}Antigravity also reads Omarchy's ~/.gemini/config/AGENTS.md, which links into the checkout (<dotfiles>/home/AGENTS.md)"

# Omarchy writes to its files again: its theme sync sets another Claude theme
# (with jq and mv, as omarchy-theme-set-claude does), a model key is removed
# by hand, and omarchy-reinstall-configs puts back its default Herdr config.
# The next rebuild merges again: Omarchy's new theme stays, the repo's model
# and keys return, and the one backup from the first change is not replaced.
jq '.theme = "custom:omarchy-next" | del(.model)' "$FHOME/.claude/settings.json" >"$F/s.json" && mv "$F/s.json" "$FHOME/.claude/settings.json"
cp "$REPO/tests/omarchy-defaults/herdr/config.toml" "$FHOME/.config/herdr/config.toml"
backups_before="$(cd "$FHOME" && find . -name '*.omarchy-default' -exec cksum {} + | LC_ALL=C sort)"
run "$CHECKOUT/rebuild.sh"
expect_exit 0
expect_no_calls
expect_json .claude/settings.json '.theme' '"custom:omarchy-next"'
expect_json .claude/settings.json '.model' '"opus"'
expect_toml .config/herdr/config.toml keys prefix '"ctrl+b"'
grep -q 'ctrl+space' "$FHOME/.config/herdr/config.toml" && bad "Omarchy's Herdr prefix came back" || ok
[[ "$(cd "$FHOME" && find . -name '*.omarchy-default' -exec cksum {} + | LC_ALL=C sort)" == "$backups_before" ]] && ok || bad "a backup was added or replaced"
before="$(snapshot)"
run "$CHECKOUT/rebuild.sh"
expect_no_calls
[[ "$(snapshot)" == "$before" ]] && ok || bad "a run after the re-merge changed the fixture"

# Then a missing owned package, a conflicting copy in front of Omarchy's and a
# shadowed command each fail it.
rm -rf "$ROOT/var/lib/pacman/local/tree-1.0-1" "$ROOT/usr/bin/tree"
mkdir -p "$FHOME/.local/bin"; executable "$FHOME/.local/bin/jq"
executable "$F/extra/bin/fd"; CPATH="$CPATH:$F/extra/bin"
run "$CHECKOUT/verify.sh"
expect_exit 1
expect_out "✗  tree: available"
expect_out "✗  jq: conflict"
expect_out "✗  fd: shadowed"
CPATH="${CPATH%:"$F/extra/bin"}"; rm -f "$FHOME/.local/bin/jq"

# update.sh relinks a missing hook, hands over to omarchy update, then names
# the managed packages the stable channel holds back: the ones the edge
# channel has newer, and Claude Desktop when Anthropic has released a build no
# channel packages. An update that ran fine but left an app behind with no
# word of why read as if update.sh were broken. Everything after omarchy
# update only reads: the edge comparison uses a throwaway database under
# fakeroot, never sudo or the channel switch.
rm "$FHOME/.config/omarchy/hooks/post-update.d/dotfiles"
repo_before="$(repo_state)"
CLAUDE_APT="downloads.claude.ai/claude-desktop/apt/stable/dists/stable/main/binary-arm64/Packages"
mkdir -p "$SERVE/$(dirname "$CLAUDE_APT")"
printf 'Package: claude-desktop\nVersion: 0.9.0\n\nPackage: claude-desktop\nVersion: 1.0.1\n\nPackage: other\nVersion: 9.0\n' >"$SERVE/$CLAUDE_APT"
printf 'bitwarden 1.0-1 -> 1.1-1\nlinux-firmware 1.0-1 -> 2.0-1\n' >"$SERVE/edge-upgrades"
run "$CHECKOUT/update.sh"
expect_exit 0
sed -i -E 's#/[^ ]*/dotfiles-held-back\.[A-Za-z0-9]+#<tmp>#g' "$F/calls.log"
expect_calls "omarchy update" "omarchy apply pacman --render edge <tmp>/conf" \
  "fakeroot -- pacman -Sy --config <tmp>/conf/pacman.conf --dbpath <tmp>/db --logfile /dev/null --disable-sandbox-filesystem" \
  "pacman -Qu --config <tmp>/conf/pacman.conf --dbpath <tmp>/db" "pacman -Q claude-desktop" "curl https://$CLAUDE_APT"
expect_link .config/omarchy/hooks/post-update.d/dotfiles "$FHOME/.dotfiles/platforms/omarchy/post-update.sh"
expect_out "Held back by the stable channel"
expect_out "bitwarden 1.0-1 installed; the edge channel has 1.1-1"
expect_out "claude-desktop 1.0 installed; Anthropic has released 1.0.1, which no Omarchy channel packages yet"
grep -q 'linux-firmware' "$F/out.txt" && bad "a package packages.tsv does not manage was named" || ok

# When the edge channel and Anthropic have nothing newer, it says nothing is held back.
rm "$SERVE/edge-upgrades"
printf 'Package: claude-desktop\nVersion: 1.0\n' >"$SERVE/$CLAUDE_APT"
run "$CHECKOUT/update.sh"
expect_exit 0
expect_out "no managed package is held back by the channel"

# The hook, run as omarchy-hook runs it (bash <file>, no shell PATH set up),
# after a newer alpha was published: npm globals and skills update, the newer
# verified recipe is built, and nothing pulls or edits the checkout.
ALPHA2=0.8.19-alpha.190
publish_alpha "$ALPHA2"
NPM_VERSION=1.1.0 run "$FHOME/.config/omarchy/hooks/post-update.d/dotfiles"
expect_exit 0
hook_calls=("npm ls -g --depth=0 --json")
while IFS= read -r e; do
  name="$(sed -E 's/[[:space:]]*#.*//; s/[[:space:]]+$//' <<<"$e")"
  [[ -z "$name" || "$name" == @earendil-works/pi-coding-agent ]] && continue
  hook_calls+=("npm view $name version" "npm install -g --no-fund --no-audit $name@latest" "npm ls -g --depth=0 --json")
done <"$REPO/home/npm-globals.txt"
hook_calls+=("npx -y skills update -g -y" "pacman -Q infinitary-alpha-bin" "curl $BUILDS_URL"
  "curl https://downloads.getinfinitary.com/releases/v$ALPHA2/infinitary-alpha-bin-$ALPHA2-arm64.PKGBUILD"
  "makepkg -si --noconfirm")
expect_calls "${hook_calls[@]}"
grep -q '^git ' "$F/calls.log" && bad "the hook ran git" || ok
[[ "$(repo_state)" == "$repo_before" ]] && ok || bad "update or the hook changed the checkout"
[[ "$(cat "$FHOME/.local/state/dotfiles/infinitary-alpha.sha256")" == *" $ALPHA2" ]] && ok || bad "newer alpha not recorded"

expect_out "gh-axi 1.0.0 → 1.1.0"

# Run again with nothing new published: the alpha is current, so no download
# of the recipe, and every npm global is already the registry's latest, so
# none is reinstalled and the output says so (an update that printed
# "Installing gh-axi@latest (was 1.1.0)" for an unchanged package read as if
# updating did nothing).
NPM_VERSION=1.1.0 run "$FHOME/.config/omarchy/hooks/post-update.d/dotfiles"
expect_exit 0
grep -q 'makepkg' "$F/calls.log" && bad "an unchanged alpha was rebuilt" || ok
expect_out "Infinitary alpha $ALPHA2 is current"
grep -q '^npm install' "$F/calls.log" && bad "an npm global already at latest was reinstalled" || ok
expect_out "gh-axi@1.1.0 (already latest)"
grep -qF 'Installing' "$F/out.txt" && bad "an unchanged npm global was reported as installing" || ok

# A recipe whose bytes do not match the published SHA-256 is never built.
fixture alpha-mismatch
omarchy_fresh; publish_alpha "$ALPHA" "" "$(printf '%064d' 7)"
run "$REPO/platforms/omarchy/infinitary-alpha.sh" install
expect_exit 1
expect_out "unverified, not installed"
grep -q makepkg "$F/calls.log" && bad "makepkg ran on an unverified recipe" || ok

# A recipe address outside the release's download folder is never fetched.
fixture alpha-off-site
omarchy_fresh; publish_alpha "$ALPHA" "" "" "https://example.com/v$ALPHA/infinitary-alpha-bin.PKGBUILD"
run "$REPO/platforms/omarchy/infinitary-alpha.sh" install
expect_exit 1
expect_out "not in the release's download folder"
expect_calls "pacman -Q infinitary-alpha-bin" "curl $BUILDS_URL"

# Bootstrap with a Git identity already set asks nothing and sets nothing.
fixture bootstrap-identity
omarchy_fresh; publish_alpha "$ALPHA"
printf 'user.name=Jane Doe\nuser.email=jane@example.com\n' >"$FHOME/.gitconfig"
run "$CHECKOUT/bootstrap.sh"
expect_exit 0
expect_calls "git config --global user.name" "git config --global user.email" "${FRESH_CALLS[@]}"
expect_link .dotfiles "$REPO"
expect_out "gh auth login"
# The closing steps say docker runs with sudo here, and what supabase start
# needs instead.
expect_out "docker runs with sudo, Omarchy's default, which this setup keeps:"
expect_out "supabase start needs docker without sudo."
expect_out "    omarchy setup security sudoless docker"
expect_out "Then run ./verify.sh."

# Without one, it asks for both and sets them.
fixture bootstrap-no-identity
omarchy_fresh; publish_alpha "$ALPHA"
INPUT=$'Jane Doe\njane@example.com' run "$CHECKOUT/bootstrap.sh"
expect_exit 0
expect_calls "git config --global user.name" "git config --global user.name Jane Doe" \
  "git config --global user.email" "git config --global user.email jane@example.com" "${FRESH_CALLS[@]}"

# With Sudoless Docker already on and applied, the closing steps say docker
# works without sudo and ask nothing more of it.
fixture bootstrap-sudoless-docker
omarchy_fresh; publish_alpha "$ALPHA"; docker_access_state direct
printf 'user.name=Jane Doe\nuser.email=jane@example.com\n' >"$FHOME/.gitconfig"
run "$CHECKOUT/bootstrap.sh"
expect_exit 0
expect_out "docker runs without sudo (Sudoless Docker is on)"
grep -qF 'sudoless docker' "$F/out.txt" && bad "bootstrap still gives the Sudoless Docker step: $(grep -F 'sudoless docker' "$F/out.txt")" || ok
expect_out "Then run ./verify.sh."

# A legacy Omarchy Mac install and an ambiguous one: every command stops at
# the gate with the check's exit code, before any call or change.
for kind in legacy ambiguous; do
  fixture "gate-$kind"
  apple_m1_pro
  if [[ "$kind" == legacy ]]; then
    os_release "Arch Linux ARM"; pkg omarchy-mac 1.9.0-1
    mkdir -p "$ROOT/etc"
    printf '[options]\nArchitecture = aarch64\n\n[omarchy-aarch64]\nServer = https://omarchy-mac-repo.example/$arch\n' >"$ROOT/etc/pacman.conf"
  else
    omarchy_fresh
    mkdir -p "$FHOME/.local/share/omarchy/bin"
  fi
  before="$(snapshot)"
  for cmd in bootstrap rebuild update verify; do
    run "$CHECKOUT/$cmd.sh"
    expect_exit 2
    expect_no_calls
    expect_out "compat-check.sh exited 2; nothing was changed."
    expect_out "edition: $kind"
  done
  [[ "$(snapshot)" == "$before" ]] && ok || bad "a stopped command changed the fixture"
done

# A package row the local index does not list stays out of the one
# omarchy pkg add, whose single pacman transaction it would abort, and is named.
fixture rebuild-unindexed
omarchy_fresh; publish_alpha "$ALPHA"
mapfile -t added < <(map_rows add-pacman | cut -f5 | sed 's/|.*//')
missing_decl="$(map_rows add-pacman | head -n1 | cut -f1)"
entries=(); for p in "${added[@]:1}"; do entries+=("$p-1.0-1"); done
while IFS="$TAB" read -r _ _ _ _ p _; do entries+=("${p%%|*}-1.0-1"); done < <(map_rows add-agent)
rm -rf "$F/syncwork/extra"; syncdb extra "${entries[@]}"
run "$CHECKOUT/rebuild.sh"
grep -qxF "omarchy pkg add ${added[*]:1}" "$F/calls.log" && ok || bad "pkg add was not called with only the indexed packages: $(grep '^omarchy pkg add' "$F/calls.log")"
expect_out "$missing_decl: not in the local package index, so not added"
run "$CHECKOUT/verify.sh"
expect_exit 1
expect_out "$missing_decl: unknown"

# Rules someone wrote in ~/.agents/AGENTS.md are kept as a backup before the
# link replaces the file; Ghostty, when not installed, gets no merge.
fixture rebuild-own-rules
omarchy_fresh; publish_alpha "$ALPHA"
printf '# My rules\nAlways run the tests.\n' >"$FHOME/.agents/AGENTS.md"
entries=(); while IFS="$TAB" read -r _ _ _ _ p _; do [[ "$p" == ghostty ]] || entries+=("${p%%|*}-1.0-1"); done < <(map_rows add-pacman; map_rows add-agent)
rm -rf "$F/syncwork/extra"; syncdb extra "${entries[@]}"
run "$CHECKOUT/rebuild.sh"
expect_link .agents/AGENTS.md "$FHOME/.dotfiles/home/AGENTS.md"
backup="$(find "$FHOME/.agents" -maxdepth 1 -name 'AGENTS.md.backup-*' | head -n1)"
[[ -n "$backup" ]] && grep -q 'Always run the tests.' "$backup" && ok || bad "the personal rules were not kept as a backup"
same "$FHOME/.config/ghostty/config" "$REPO/tests/omarchy-defaults/ghostty/config" && ok || bad "Ghostty's config changed without Ghostty installed"
[[ ! -e "$FHOME/.config/ghostty/config.omarchy-default" ]] && ok || bad "Ghostty's config was backed up without a change"

# On macOS the four commands never reach platforms/omarchy: a copy of the
# checkout whose Omarchy scripts are tripwires runs each Mac command.
fixture macos-dispatch
OS=Darwin; MACHINE=arm64
CHECKOUT="$F/checkout"
mkdir -p "$CHECKOUT"
(cd "$REPO" && tar --exclude=./.git -cf - .) | (cd "$CHECKOUT" && tar -xf -)
for cmd in bootstrap rebuild update verify; do
  printf '#!/bin/sh\necho "omarchy-%s reached" >> "%s"\n' "$cmd" "$F/tripwire.log" >"$CHECKOUT/platforms/omarchy/$cmd.sh"
  chmod +x "$CHECKOUT/platforms/omarchy/$cmd.sh"
  run "$CHECKOUT/$cmd.sh"
  grep -q '^omarchy ' "$F/calls.log" && bad "macOS $cmd.sh ran an omarchy command" || ok
done
[[ ! -e "$F/tripwire.log" ]] && ok || bad "macOS reached the Omarchy scripts: $(tr '\n' ';' <"$F/tripwire.log")"
# And on Linux the same copy does reach them, so the tripwire can fire.
OS=Linux
run "$CHECKOUT/verify.sh"
[[ "$(cat "$F/tripwire.log" 2>/dev/null)" == "omarchy-verify reached" ]] && ok || bad "Linux did not reach platforms/omarchy/verify.sh"

printf '%d passed, %d failed\n' "$PASSED" "$FAILED"
[[ $FAILED -eq 0 ]]

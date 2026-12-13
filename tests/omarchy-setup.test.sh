#!/usr/bin/env bash
# Fixture tests for the Omarchy setup: ./bootstrap.sh, ./rebuild.sh,
# ./update.sh and ./verify.sh on Linux, platforms/omarchy/ behind them, the
# post-update hook and the Infinitary alpha installer. The intent they test:
# Omarchy's own commands install what platforms/omarchy/packages.tsv asks
# for, the compat-check gate stops a legacy or ambiguous edition before any
# change, a second run and a dry run change nothing, and the Mac never reaches
# the Omarchy scripts.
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
# logs "<name> <args>" to $FIX_LOG (uname, getconf and node are read-only
# helpers and are not logged), then does to the fixture what the real command
# would. Anything it does not know fails with 99.
write_standin() {
  cat >"$1" <<'EOF'
#!/usr/bin/env bash
name="$(basename "$0")"
ROOT="$COMPAT_ROOT"
PREFIX="$HOME/.local/share/npm-global"
log() { printf '%s\n' "$*" >>"$FIX_LOG"; }
case "$name" in uname|getconf|node|curl|mise) ;; *) log "$name $*" ;; esac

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
      *) exit 99 ;;
    esac ;;
  pacman)
    [[ "$1" == -Q ]] || exit 99
    for d in "$ROOT/var/lib/pacman/local/$2"-*; do [[ -d "$d" ]] && exit 0; done
    exit 1 ;;
  mise)
    tilde='~'; log "mise $* (in ${PWD/#"$HOME"/$tilde})"
    [[ "$1" == install ]] || exit 99
    while read -r lang ver _; do
      case "$lang" in nodejs) lang=node ;; golang) lang=go ;; esac
      [[ -n "$lang" ]] && mkdir -p "$HOME/.local/share/mise/installs/$lang/$ver"
    done <"$PWD/.tool-versions"
    for tool in $(sed -n -E 's/^([a-z-]+)[[:space:]]*=[[:space:]]*"latest".*/\1/p' "$HOME/.config/mise/conf.d/dotfiles.toml"); do
      mkdir -p "$HOME/.local/share/mise/installs/$tool/1.0.0" "$HOME/.local/share/mise/shims"
      printf '#!/bin/sh\nexit 0\n' >"$HOME/.local/share/mise/shims/$tool"; chmod +x "$HOME/.local/share/mise/shims/$tool"
    done ;;
  npm)
    case "$1" in
      ls) echo '{}' ;;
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

STANDIN_NAMES="uname getconf omarchy pacman yay mise npm node npx sudo makepkg curl git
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
  CPATH="$FHOME/.local/bin:$FHOME/.local/share/mise/shims:$FHOME/.local/share/npm-global/bin:$ROOT/usr/bin"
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

snapshot() { (cd "$F" && find root home -print | LC_ALL=C sort; find root home -type f -exec cksum {} + | LC_ALL=C sort; find root home -type l -exec readlink {} + | LC_ALL=C sort) | cksum; }
repo_state() { (cd "$REPO" && find . -path ./.git -prune -o -type f -print | LC_ALL=C sort | xargs cksum) | cksum; }

# run <command under the checkout> [args...]: stdin comes from $INPUT.
run() {
  : >"$F/calls.log"
  env -i HOME="$FHOME" PATH="$STUBS:$TOOLS" LC_ALL=C TERM=dumb \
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
expect_out "nothing was run or changed"

# Fresh Omarchy: the full set of calls, in order, then every owned link, with
# a real file in the way moved aside and Omarchy's own skill link left alone.
fixture rebuild-fresh
omarchy_fresh; publish_alpha "$ALPHA"
mkdir -p "$FHOME/.claude"; printf '#!/bin/sh\necho mine\n' >"$FHOME/.claude/statusline-command.sh"
repo_before="$(repo_state)"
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

# The same machine, run again: nothing to call, nothing to change.
before="$(snapshot)"
run "$CHECKOUT/rebuild.sh"
expect_exit 0
expect_no_calls
[[ "$(snapshot)" == "$before" ]] && ok || bad "the second run changed the fixture"
expect_out "Nothing to do"

# verify after the complete setup passes, without failing on the settings
# links a later step merges (~/.config/nvim and the rest are still missing).
run "$CHECKOUT/verify.sh"
expect_exit 0
expect_no_calls
expect_out "0 failed"
expect_out "~/.config/nvim: missing"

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

# update.sh relinks a missing hook and hands over to omarchy update; nothing else.
rm "$FHOME/.config/omarchy/hooks/post-update.d/dotfiles"
repo_before="$(repo_state)"
run "$CHECKOUT/update.sh"
expect_exit 0
expect_calls "omarchy update"
expect_link .config/omarchy/hooks/post-update.d/dotfiles "$FHOME/.dotfiles/platforms/omarchy/post-update.sh"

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
  hook_calls+=("npm install -g --no-fund --no-audit $name@latest" "npm ls -g --depth=0 --json")
done <"$REPO/home/npm-globals.txt"
hook_calls+=("npx -y skills update -g -y" "pacman -Q infinitary-alpha-bin" "curl $BUILDS_URL"
  "curl https://downloads.getinfinitary.com/releases/v$ALPHA2/infinitary-alpha-bin-$ALPHA2-arm64.PKGBUILD"
  "makepkg -si --noconfirm")
expect_calls "${hook_calls[@]}"
grep -q '^git ' "$F/calls.log" && bad "the hook ran git" || ok
[[ "$(repo_state)" == "$repo_before" ]] && ok || bad "update or the hook changed the checkout"
[[ "$(cat "$FHOME/.local/state/dotfiles/infinitary-alpha.sha256")" == *" $ALPHA2" ]] && ok || bad "newer alpha not recorded"

# Run again with nothing new published: the alpha is current, so no download of the recipe.
NPM_VERSION=1.1.0 run "$FHOME/.config/omarchy/hooks/post-update.d/dotfiles"
expect_exit 0
grep -q 'makepkg' "$F/calls.log" && bad "an unchanged alpha was rebuilt" || ok
expect_out "Infinitary alpha $ALPHA2 is current"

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
expect_out "Then run ./verify.sh."

# Without one, it asks for both and sets them.
fixture bootstrap-no-identity
omarchy_fresh; publish_alpha "$ALPHA"
INPUT=$'Jane Doe\njane@example.com' run "$CHECKOUT/bootstrap.sh"
expect_exit 0
expect_calls "git config --global user.name" "git config --global user.name Jane Doe" \
  "git config --global user.email" "git config --global user.email jane@example.com" "${FRESH_CALLS[@]}"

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

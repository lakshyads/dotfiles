#!/usr/bin/env bash
# compat-check.sh: Read-only report of how this machine fits these dotfiles,
# on macOS or Omarchy. It changes nothing: see docs/compat-check.md for scope
# and limits.
#
# Usage:
#   ./compat-check.sh          # human-readable report
#   ./compat-check.sh --tsv    # section<TAB>key<TAB>status<TAB>detail per line
#
# Exit code: 0 on macOS or a current Omarchy install; 2 when the edition is
# legacy, ambiguous, unknown or not supported; 64 on a usage error. On Omarchy,
# bootstrap, rebuild, update, verify and the post-update hook run this first
# and change nothing unless it exits 0.
#
# Only local files and a few side-effect-free commands (uname, getconf,
# sw_vers, sysctl, tar to list a package index) are read. It never runs a
# package manager, version manager, installer, network client, sudo or any
# shell startup file. Paths under the home folder print as ~, the checkout as
# <dotfiles>, other users' homes as /<user-home>; user, host and account names
# are never printed.
#
# Test seams (tests/compat-check.test.sh, tests/omarchy-setup.test.sh): COMPAT_ROOT prefixes every system
# path (/etc, /var, /proc, /sys, /usr, /opt), COMPAT_PATH replaces the PATH
# whose executables are inspected. Both default to the live machine.

# shellcheck disable=SC2088  # tildes in display labels are intentional

set -uo pipefail

DOTFILES_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
MAP="$DOTFILES_DIR/platforms/omarchy/packages.tsv"
ROOT="${COMPAT_ROOT:-}"
ROOT_L="${ROOT%/}"
# Physical paths throughout, so a root or home reached through a link (macOS's
# /var is one) still matches the paths links resolve to.
[[ -n "$ROOT" ]] && ROOT="$(cd -P "$ROOT" && pwd -P)"
HOME_P="$(cd -P "$HOME" 2>/dev/null && pwd -P || printf '%s' "$HOME")"
SCAN_PATH="${COMPAT_PATH:-$PATH}"
NPM_PREFIX="${NPM_CONFIG_PREFIX:-$HOME/.local/share/npm-global}"
NPM_PREFIX_P="$(cd -P "$NPM_PREFIX" 2>/dev/null && pwd -P || printf '%s' "$NPM_PREFIX")"
TAB=$'\t'

FORMAT=text
case "${1:-}" in
  "") ;;
  --tsv) FORMAT=tsv ;;
  -h|--help) sed -n '2,13p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
  *) echo "usage: $0 [--tsv]" >&2; exit 64 ;;
esac

# ── Output ────────────────────────────────────────────────────────────────────

# Folders under home that are not dot-folders (a projects folder, a checkout
# named after an account) can carry personal names, so only their kind shows.
redact() {
  # A literal ~ in a replacement is tilde-expanded by Bash 5.2+, hence the variable.
  local s="$1" tilde='~' label='<dotfiles>'
  if [[ -n "$ROOT" ]]; then
    s="${s//"$ROOT"/}"
    s="${s//"$ROOT_L"/}"
  fi
  s="${s//"$DOTFILES_DIR"/$label}"
  if [[ -n "${HOME:-}" && "$HOME" != "/" ]]; then
    s="${s//"$HOME_P"/$tilde}"
    s="${s//"$HOME"/$tilde}"
  fi
  printf '%s' "$s" | sed -E \
    -e 's#(^|[[:space:](])/(Users|home)/[^/[:space:]]+#\1/<user-home>#g' \
    -e 's#~/[^.<[:space:]][^[:space:],;)]*#~/<private-path>#g'
}

RECORDS=""
emit() {
  local detail
  detail="$(redact "$4")"
  RECORDS="$RECORDS$1$TAB$2$TAB$3$TAB$detail"$'\n'
}

# Records print grouped by section, in this order, whatever order they were found in.
render() {
  local section width
  # Fits most keys; the few longer ones (deep link paths) just push their detail right.
  width="$(awk -F'\t' 'length($2) > w { w = length($2) } END { print (w > 36 ? 36 : w) }' <<<"$RECORDS")"
  for section in Platform Omarchy Software Executables Runtimes Links Summary; do
    if [[ "$FORMAT" == tsv ]]; then
      awk -F'\t' -v s="$section" '$1 == s' <<<"$RECORDS"
      continue
    fi
    awk -F'\t' -v s="$section" '$1 == s' <<<"$RECORDS" | grep -q . || continue
    printf '\n== %s\n' "$section"
    awk -F'\t' -v s="$section" -v w="$width" '$1 == s { printf("  %-11s %-" w "s  %s\n", $3, $2, $4) }' <<<"$RECORDS"
  done
  if [[ "$FORMAT" == text ]]; then
    printf '\n== Totals\n  '
    awk -F'\t' 'NF { print $3 }' <<<"$RECORDS" | sort | uniq -c | awk '{ printf "%s %s   ", $1, $2 } END { print "" }'
  fi
}

# ── Small readers ─────────────────────────────────────────────────────────────

# Command output with stderr dropped; empty when the command is missing.
probe() { command -v "$1" >/dev/null 2>&1 && "$@" 2>/dev/null; }

# The physical path with every link resolved, including links in parent
# folders (~/.dotfiles is one). No realpath: macOS lacks it before macOS 13.
canonical() {
  local p="$1" t i=0 dir
  while [[ -L "$p" && $i -lt 40 ]]; do
    t="$(readlink "$p")"
    case "$t" in /*) p="$t" ;; *) p="$(dirname "$p")/$t" ;; esac
    i=$((i+1))
  done
  dir="$(cd -P "$(dirname "$p")" 2>/dev/null && pwd -P)" || { printf '%s' "$p"; return; }
  printf '%s/%s' "${dir%/}" "$(basename "$p")"
}

under() { [[ "$1" == "$2" || "$1" == "$2"/* ]]; }

# ── Platform ──────────────────────────────────────────────────────────────────

OS="$(probe uname -s)"
MACHINE="$(probe uname -m)"
PAGE_SIZE="$(probe getconf PAGESIZE)"
OS_KIND=unknown
CPU=unknown
EDITION=unknown

detect_platform() {
  case "$OS" in
    Darwin)
      OS_KIND=macos
      local ver arm64 translated chip
      ver="$(probe sw_vers -productVersion)"
      arm64="$(probe sysctl -n hw.optional.arm64)"
      translated="$(probe sysctl -n sysctl.proc_translated)"
      chip="$(probe sysctl -n machdep.cpu.brand_string)"
      emit Platform os ok "macOS ${ver:-version unknown}"
      if [[ "$MACHINE" == arm64 ]]; then
        CPU=apple-silicon
        emit Platform cpu ok "Apple Silicon (${chip:-chip unknown})"
      elif [[ "$MACHINE" == x86_64 && "$arm64" == 1 ]]; then
        CPU=apple-silicon
        emit Platform cpu warn "Apple Silicon, but this shell runs under Rosetta (x86_64${translated:+, translated=$translated}); Homebrew paths will differ"
      elif [[ "$MACHINE" == x86_64 ]]; then
        CPU=x86
        emit Platform cpu warn "Intel Mac (${chip:-x86_64}); configuration.nix targets aarch64-darwin and /opt/homebrew"
      else
        emit Platform cpu unknown "unrecognized architecture: ${MACHINE:-none}"
      fi
      EDITION=macos
      ;;
    Linux)
      OS_KIND=linux
      local name="" dt="" vendor=none tokens
      if [[ -r "$ROOT/etc/os-release" ]]; then
        name="$(sed -n 's/^PRETTY_NAME=//p' "$ROOT/etc/os-release" | tr -d '"')"
      fi
      emit Platform os ok "Linux (${name:-os-release unreadable})"
      for dt in "$ROOT/proc/device-tree/compatible" "$ROOT/sys/firmware/devicetree/base/compatible"; do
        [[ -r "$dt" ]] && break
        dt=""
      done
      if [[ -n "$dt" ]]; then
        # The compatible property is a NUL-separated list; only vendor prefixes count.
        tokens="$(tr '\0' '\n' <"$dt")"
        if grep -q '^apple,' <<<"$tokens" && grep -q '^qcom,' <<<"$tokens"; then
          vendor=contradiction
        elif grep -q '^apple,' <<<"$tokens"; then
          vendor=apple
        elif grep -q '^qcom,' <<<"$tokens"; then
          vendor=qcom
        fi
      fi
      case "$MACHINE:$vendor" in
        *:contradiction)
          emit Platform cpu unknown "device tree names both Apple and Qualcomm hardware" ;;
        aarch64:apple)
          CPU=apple-silicon
          emit Platform cpu ok "Apple Silicon (device tree: $(head -n1 <<<"$tokens"))" ;;
        aarch64:qcom)
          CPU=other-arm
          emit Platform cpu ok "ARM, not Apple: Qualcomm Snapdragon" ;;
        aarch64:*)
          CPU=other-arm
          emit Platform cpu ok "ARM, not Apple (no Apple device tree)" ;;
        x86_64:apple|x86_64:qcom)
          emit Platform cpu unknown "CPU is x86_64 but the device tree names $vendor hardware" ;;
        x86_64:*)
          CPU=x86
          emit Platform cpu ok "x86_64" ;;
        *)
          emit Platform cpu unknown "unrecognized architecture: ${MACHINE:-none}" ;;
      esac
      ;;
    *)
      emit Platform os unknown "unsupported OS: ${OS:-uname unavailable}"
      ;;
  esac

  if [[ -z "$PAGE_SIZE" ]]; then
    emit Platform page-size unknown "getconf PAGESIZE unavailable"
  elif [[ "$CPU" == apple-silicon && "$OS_KIND" == linux && "$PAGE_SIZE" != 16384 ]]; then
    emit Platform page-size warn "$PAGE_SIZE bytes; Apple Silicon Linux kernels normally use 16384"
  elif [[ "$PAGE_SIZE" == 16384 && "$OS_KIND" == linux ]]; then
    emit Platform page-size ok "16384 bytes (16 KiB): x86 emulation and some native extensions need a live test"
  else
    emit Platform page-size ok "$PAGE_SIZE bytes"
  fi
}

# ── Omarchy edition, version and channel ─────────────────────────────────────

LOCALDB="$ROOT/var/lib/pacman/local"
SYNCDB="$ROOT/var/lib/pacman/sync"
PACMAN_CONF="$ROOT/etc/pacman.conf"
LOCAL_INDEX=""   # name<TAB>version of every installed package
SYNC_INDEX=""    # name<TAB>repo of every package in the local sync databases
SYNC_STATE=missing

load_pacman_indexes() {
  if [[ -d "$LOCALDB" ]]; then
    # desc files list %NAME% before %VERSION%.
    LOCAL_INDEX="$(find "$LOCALDB" -mindepth 2 -maxdepth 2 -name desc -print0 2>/dev/null |
      xargs -0 awk '/^%NAME%$/ { getline n } /^%VERSION%$/ { getline v; print n "\t" v }' 2>/dev/null)"
  fi
  local db repo lister=tar
  command -v bsdtar >/dev/null 2>&1 && lister=bsdtar
  for db in "$SYNCDB"/*.db; do
    [[ -f "$db" ]] || continue
    repo="$(basename "$db" .db)"
    SYNC_STATE=present
    SYNC_INDEX="$SYNC_INDEX$("$lister" -tf "$db" 2>/dev/null |
      sed -n -E 's#^(\./)?([^/]+)/desc$#\2#p' |
      sed -E "s/-[^-]+-[^-]+\$/$TAB$repo/")"$'\n'
  done
}

pkg_version() { awk -F'\t' -v n="$1" '$1 == n { print $2; exit }' <<<"$LOCAL_INDEX"; }
pkg_repo()    { awk -F'\t' -v n="$1" '$1 == n { print $2; exit }' <<<"$SYNC_INDEX"; }

# repo<TAB>key<TAB>value for pacman.conf, following Include lines one level.
pacman_conf_entries() {
  [[ -r "$PACMAN_CONF" ]] || return 0
  local repo="" line key value inc
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    [[ "$line" =~ ^[[:space:]]*$ ]] && continue
    if [[ "$line" =~ ^[[:space:]]*\[([^]]+)\] ]]; then
      repo="${BASH_REMATCH[1]}"
      printf '%s\tsection\t\n' "$repo"
      continue
    fi
    [[ "$line" == *=* ]] || continue
    key="$(sed -E 's/^[[:space:]]*([^=[:space:]]+).*/\1/' <<<"$line")"
    value="$(sed -E 's/^[^=]*=[[:space:]]*//; s/[[:space:]]+$//' <<<"$line")"
    if [[ "$key" == Include ]]; then
      inc="$ROOT$value"
      [[ -r "$inc" ]] && sed -n -E 's/^[[:space:]]*Server[[:space:]]*=[[:space:]]*([^[:space:]]+).*/\1/p' "$inc" |
        while IFS= read -r value; do printf '%s\tServer\t%s\n' "$repo" "$value"; done
    else
      printf '%s\t%s\t%s\n' "$repo" "$key" "$value"
    fi
  done <"$PACMAN_CONF"
}

# Mirrors omarchy-version-channel: the mirror list and the pkgs.omarchy.org
# server each name a channel, and they can disagree mid-switch.
channel_of_servers() {
  local mirror=unknown pkgs=unknown ml="$ROOT/etc/pacman.d/mirrorlist" re='^[[:space:]]*Server[[:space:]]*=[[:space:]]*https://'
  if [[ -r "$ml" ]]; then
    if grep -Eq "${re}(arm-)?stable-mirror\.omarchy\.org/" "$ml"; then mirror=stable
    elif grep -Eq "${re}(arm-)?rc-mirror\.omarchy\.org/" "$ml"; then mirror=rc
    elif grep -Eq "${re}(arm-)?mirror\.omarchy\.org/" "$ml"; then mirror=edge
    fi
  fi
  if [[ -r "$PACMAN_CONF" ]]; then
    if grep -Eq "${re}pkgs\.omarchy\.org/stable/" "$PACMAN_CONF"; then pkgs=stable
    elif grep -Eq "${re}pkgs\.omarchy\.org/rc/" "$PACMAN_CONF"; then pkgs=rc
    elif grep -Eq "${re}pkgs\.omarchy\.org/edge/" "$PACMAN_CONF"; then pkgs=edge
    fi
  fi
  printf '%s %s' "$mirror" "$pkgs"
}

# What an old-style ~/.local/share/omarchy checkout is. Only well-known public
# owners are named; a fork's owner may be the person's own account.
describe_checkout() {
  local cfg="$1/.git/config" url owner repo
  url="$( [[ -r "$cfg" ]] && sed -n -E 's/^[[:space:]]*url[[:space:]]*=[[:space:]]*//p' "$cfg" | head -n1)"
  url="${url%.git}"
  if [[ -z "$url" ]]; then printf 'a checkout with no git remote (pre-package layout or a fork)'; return; fi
  repo="${url##*/}"
  owner="${url%/*}"; owner="${owner##*[/:]}"
  case "$owner/$repo" in
    basecamp/omarchy|omacom/omarchy) printf 'a pre-4 Omarchy checkout (%s/%s); Omarchy documents an upgrade path for it' "$owner" "$repo" ;;
    */omarchy-mac) [[ "$owner" == malik-na ]] || owner="<other-owner>"
      printf 'a legacy Omarchy Mac checkout (%s/%s); Omarchy says it needs a fresh install' "$owner" "$repo" ;;
    *) printf 'a checkout of a fork (<other-owner>/%s)' "$repo" ;;
  esac
}

# A real legacy checkout, as opposed to the link to /usr/share/omarchy (or the
# temporary overlay in ~/.local/state/omarchy) that the upgrade to Omarchy 4
# leaves behind for terminals that still use the old path.
legacy_checkout() {
  local d="$HOME/.local/share/omarchy"
  [[ -d "$d" && ! -L "$d" ]] || return 1
  [[ -d "$d/.git" || -d "$d/bin" ]]
}

detect_omarchy() {
  [[ "$OS_KIND" == linux ]] || return 0
  load_pacman_indexes

  local ver_pkg="" ver="" conf dev_path="" legacy_reasons="" checkout="$HOME/.local/share/omarchy"
  if [[ -L "$checkout" ]]; then
    emit Omarchy old-path info "$checkout links to $(canonical "$checkout") (left by the upgrade to Omarchy 4)"
  fi
  for ver_pkg in omarchy-dev omarchy; do
    ver="$(pkg_version "$ver_pkg")"
    [[ -n "$ver" ]] && break
  done
  [[ -n "$ver" ]] || ver_pkg=""
  conf="$(pacman_conf_entries)"

  # Legacy Omarchy Mac markers, as omarchy-update-legacy-mac-check reads them.
  if awk -F'\t' '$1 == "omarchy-aarch64"' <<<"$conf" | grep -q .; then
    legacy_reasons="$legacy_reasons; pacman.conf has the legacy [omarchy-aarch64] repository"
  fi
  if awk -F'\t' '$1 == "aur" && $2 == "Server"' <<<"$conf" | grep -qi 'archlinuxarm\.org'; then
    legacy_reasons="$legacy_reasons; pacman.conf has Arch Linux ARM's retired [aur] mirror"
  fi
  local usage
  usage="$(awk -F'\t' '$1 == "omarchy" && $2 == "Usage" { print $3 }' <<<"$conf" | tr ' ' '\n' | sed '/^$/d')"
  if [[ -n "$usage" ]] && ! grep -qx All <<<"$usage" &&
     { ! grep -qx Sync <<<"$usage" || ! grep -qx Install <<<"$usage" || ! grep -qx Upgrade <<<"$usage"; }; then
    legacy_reasons="$legacy_reasons; [omarchy] repository Usage is restricted to: $(tr '\n' ' ' <<<"$usage" | sed 's/ $//')"
  fi
  if [[ -n "${OMARCHY_PATH:-}" && "${OMARCHY_PATH%/}" != /usr/share/omarchy ]]; then
    dev_path="${OMARCHY_PATH%/}"
  fi
  legacy_reasons="${legacy_reasons#; }"

  # omarchy-mac is a package of the current Apple Silicon edition too, so its
  # presence is reported but never decides the edition.
  local p v
  for p in omarchy-mac omarchy-mac-boot; do
    v="$(pkg_version "$p")"
    [[ -n "$v" ]] && emit Omarchy "$p" info "installed $v (current and legacy Mac installs both use this name; not decisive)"
  done

  if [[ -n "$ver_pkg" && -z "$legacy_reasons" ]]; then
    if [[ -n "$dev_path" ]]; then
      EDITION=current
      emit Omarchy edition ok "current, linked to a source checkout at $dev_path (dev)"
    elif legacy_checkout; then
      EDITION=ambiguous
      emit Omarchy edition ambiguous "package $ver_pkg is installed, and $checkout is still $(describe_checkout "$checkout"); check which one is in use before any rebuild"
    elif [[ -d "$ROOT/usr/share/omarchy" ]]; then
      EDITION=current
      emit Omarchy edition ok "current (package $ver_pkg, files in /usr/share/omarchy)"
    else
      EDITION=ambiguous
      emit Omarchy edition ambiguous "package $ver_pkg is recorded but /usr/share/omarchy is missing"
    fi
  elif [[ -n "$ver_pkg" ]]; then
    EDITION=ambiguous
    emit Omarchy edition ambiguous "package $ver_pkg is installed, but $legacy_reasons; Omarchy's Mac guide says a legacy Omarchy Mac install needs a fresh install"
  elif [[ -n "$legacy_reasons" ]]; then
    EDITION=legacy
    emit Omarchy edition legacy "no omarchy package; $legacy_reasons. Legacy Omarchy Mac gets no more Omarchy updates"
  elif legacy_checkout; then
    EDITION=legacy
    emit Omarchy edition legacy "no omarchy package; $checkout is $(describe_checkout "$checkout")"
  else
    EDITION=not-omarchy
    emit Omarchy edition unknown "no Omarchy package, checkout or repository found; this Linux is not supported by these dotfiles"
    return 0
  fi

  if [[ -n "$ver" ]]; then
    emit Omarchy version ok "${ver%-*} (package $ver_pkg $ver)"
  else
    emit Omarchy version unknown "no omarchy or omarchy-dev package recorded"
  fi

  local servers mirror pkgs
  servers="$(channel_of_servers)"; mirror="${servers% *}"; pkgs="${servers#* }"
  if [[ -n "$dev_path" ]]; then
    emit Omarchy channel ok "dev (OMARCHY_PATH points away from /usr/share/omarchy)"
  elif [[ -n "$(pkg_version omarchy-dev)" && -n "$(pkg_version omarchy-settings-dev)" ]]; then
    emit Omarchy channel ok "edge (omarchy-dev and omarchy-settings-dev are installed)"
  elif [[ -n "$(pkg_version omarchy)" && -n "$(pkg_version omarchy-settings)" ]]; then
    case "$mirror" in
      stable|rc)
        if [[ "$mirror" == "$pkgs" ]]; then
          emit Omarchy channel ok "$mirror"
        else
          emit Omarchy channel warn "$mirror (mirror list) but $pkgs (pkgs.omarchy.org server in pacman.conf)"
        fi ;;
      *) emit Omarchy channel unknown "mirror list names no stable or rc Omarchy mirror (mirror=$mirror, packages=$pkgs)" ;;
    esac
  else
    emit Omarchy channel unknown "the omarchy and omarchy-settings packages are not both installed"
  fi

  if [[ "$SYNC_STATE" == present ]]; then
    local newest
    local db
    newest=""
    for db in "$SYNCDB"/*.db; do
      [[ -z "$newest" || "$db" -nt "$newest" ]] && newest="$db"
    done
    emit Omarchy package-index ok "local sync databases read as they are, not refreshed (newest: $(basename "$newest"), $(date -r "$newest" +%Y-%m-%d 2>/dev/null || echo 'date unknown'))"
  else
    emit Omarchy package-index unknown "no local sync database; availability is reported as unknown"
  fi
}

# ── Declarations ──────────────────────────────────────────────────────────────

# Quoted names inside one list of configuration.nix's homebrew block.
nix_list() {
  awk -v list="$1" '
    $0 ~ "^[[:space:]]*" list "[[:space:]]*=[[:space:]]*\\[" { inside = 1; next }
    inside && /^[[:space:]]*\];/ { inside = 0 }
    inside && match($0, /"[^"]+"/) { print substr($0, RSTART + 1, RLENGTH - 2) }
  ' "$DOTFILES_DIR/configuration.nix"
}

list_entries() { sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^[[:space:]]*$/d' "$1"; }

# npm-globals.txt entries: name or name@version (a leading @ is a scope).
npm_name() { local e="$1"; if [[ "$e" == @*/*@* || ( "$e" != @* && "$e" == *@* ) ]]; then printf '%s' "${e%@*}"; else printf '%s' "$e"; fi; }
npm_pin()  { local e="$1" n; n="$(npm_name "$e")"; [[ "$n" != "$e" ]] && printf '%s' "${e##*@}"; }

npm_installed_version() {
  local pj="$NPM_PREFIX/lib/node_modules/$1/package.json"
  [[ -r "$pj" ]] && sed -n -E 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$pj" | head -n1
}

map_row() { awk -F'\t' -v d="$1" '!/^#/ && $1 == d { print; exit }' "$MAP"; }

DECLARATIONS=""  # declaration<TAB>kind<TAB>npm-entry
collect_declarations() {
  local e
  while IFS= read -r e; do DECLARATIONS="$DECLARATIONS$e${TAB}brew$TAB"$'\n'; done < <(nix_list brews)
  while IFS= read -r e; do DECLARATIONS="$DECLARATIONS$e${TAB}cask$TAB"$'\n'; done < <(nix_list casks)
  while IFS= read -r e; do DECLARATIONS="$DECLARATIONS$e${TAB}native$TAB"$'\n'; done < <(awk -F'\t' '!/^#/ && $2 == "native" { print $1 }' "$MAP")
  while IFS= read -r e; do DECLARATIONS="$DECLARATIONS$(npm_name "$e")${TAB}npm$TAB$e"$'\n'; done < <(list_entries "$DOTFILES_DIR/home/npm-globals.txt")
}

# ── Executables: who owns each, and what shadows it ──────────────────────────

pacman_owner() {
  local rel="${1#"$ROOT"}"; rel="${rel#/}"
  [[ -d "$LOCALDB" ]] || return 0
  local f
  f="$(grep -lx -- "$rel" "$LOCALDB"/*/files 2>/dev/null | head -n1)"
  [[ -n "$f" ]] && awk '/^%NAME%$/ { getline; print; exit }' "$(dirname "$f")/desc"
}

owner_of() {
  local p="$1" real
  real="$(canonical "$p")"
  case "$p" in
    */omarchy/agent-accounts/bin/*) printf 'omarchy-agent-wrapper'; return ;;
  esac
  if under "$p" "$NPM_PREFIX" || under "$real" "$NPM_PREFIX_P"; then printf 'npm'; return; fi
  case "$p" in
    */.asdf/shims/*) printf 'asdf-shim'; return ;;
    */mise/shims/*|*/mise/installs/*) printf 'mise'; return ;;
  esac
  case "$real" in
    /nix/*|"$ROOT"/nix/*) printf 'nix'; return ;;
    "$ROOT"/opt/homebrew/*|"$ROOT"/usr/local/Cellar/*|"$ROOT"/usr/local/Caskroom/*|"$ROOT"/usr/local/Homebrew/*) printf 'homebrew'; return ;;
  esac
  if under "$p" "$HOME/.local/bin" || under "$real" "$HOME_P/.local/bin"; then printf 'user-local'; return; fi
  if [[ "$OS_KIND" == linux ]]; then
    local pkg; pkg="$(pacman_owner "$real")"
    [[ -z "$pkg" ]] && pkg="$(pacman_owner "$p")"
    if [[ -n "$pkg" ]]; then printf 'pacman:%s' "$pkg"; return; fi
    printf 'unowned'; return
  fi
  case "$p" in
    "$ROOT"/usr/bin/*|"$ROOT"/bin/*|"$ROOT"/usr/sbin/*|"$ROOT"/sbin/*) printf 'macos-system'; return ;;
  esac
  printf 'other'
}

which_all() {
  local cmd="$1" dir seen=":"
  local IFS=:
  for dir in $SCAN_PATH; do
    [[ -n "$dir" ]] || continue
    case "$seen" in *":$dir:"*) continue ;; esac
    seen="$seen$dir:"
    [[ -x "$dir/$cmd" && ! -d "$dir/$cmd" ]] && printf '%s\n' "$dir/$cmd"
  done
}

# Whether an owner is the one these dotfiles expect for a declaration.
expected_owner() {
  local owner="$1" kind="$2" omarchy="$3" packages="$4"
  if [[ "$OS_KIND" == macos ]]; then
    case "$kind" in
      brew) [[ "$owner" == homebrew ]] ;;
      native) [[ "$owner" == user-local ]] ;;
      npm) [[ "$owner" == npm ]] ;;
      *) return 0 ;;
    esac
  else
    case "$omarchy" in
      default|add-pacman|add-agent|add-aur|add-recipe|alternative)
        [[ "$owner" == pacman:* ]] || return 1
        [[ "$packages" == - ]] && return 0
        grep -qx -- "${owner#pacman:}" <<<"$(tr '|' '\n' <<<"$packages")" ;;
      add-npm) [[ "$owner" == npm ]] ;;
      add-mise) [[ "$owner" == mise ]] ;;
      *) return 0 ;;
    esac
  fi
}

# The tool folder of a path under mise's installs (installs/<tool>/<version>/...).
mise_tool_of() {
  case "$1" in */mise/installs/*) local rest="${1#*/mise/installs/}"; printf '%s' "${rest%%/*}" ;; esac
}

# Whether two mise-owned paths to one command are a single copy. `mise activate`
# puts the activated version's install folder on PATH, and an interactive
# Omarchy terminal has mise's shims on it too; a shim runs the version mise
# activated, so it is that copy. Two folders of one tool (a version and mise's
# "latest" link to it) are one copy too. Two different tools stay two copies.
same_mise_copy() {
  [[ "$1" == */mise/shims/* || "$2" == */mise/shims/* ]] && return 0
  local a b
  a="$(mise_tool_of "$1")"; b="$(mise_tool_of "$2")"
  [[ -n "$a" && "$a" == "$b" ]]
}

report_executable() {
  local decl="$1" kind="$2" cmd="$3" omarchy="$4" packages="$5"
  local hits first owner others="" same="" h o
  hits="$(which_all "$cmd")"
  [[ -n "$hits" ]] || return 0
  first="$(head -n1 <<<"$hits")"
  owner="$(owner_of "$first")"
  local effective="$owner"
  # Omarchy's account dispatchers sit in front of the real CLI on purpose.
  if [[ "$owner" == omarchy-agent-wrapper ]]; then
    local under_cli; under_cli="$(sed -n 2p <<<"$hits")"
    [[ -n "$under_cli" ]] && effective="$(owner_of "$under_cli")"
  fi
  while IFS= read -r h; do
    [[ "$h" == "$first" ]] && continue
    o="$(owner_of "$h")"
    if [[ "$owner" == mise && "$o" == mise ]] && same_mise_copy "$first" "$h"; then
      same="$same, $h"
      continue
    fi
    others="$others, $h ($o)"
  done <<<"$hits"
  others="${others#, }"
  same="${same#, }"
  local detail="$first ($owner)"
  [[ "$effective" != "$owner" ]] && detail="$detail in front of the real CLI ($effective)"
  if ! expected_owner "$effective" "$kind" "$omarchy" "$packages"; then
    emit Executables "$cmd" conflict "$detail is not the owner these dotfiles expect for $decl${others:+; also on PATH: $others}"
  elif [[ -n "$others" && "$owner" != omarchy-agent-wrapper ]]; then
    emit Executables "$cmd" shadowed "$detail wins over $others"
  else
    emit Executables "$cmd" ok "$detail${same:+, the same mise tool as $same}"
  fi
}

# ── Software ──────────────────────────────────────────────────────────────────

HB_PREFIX="$ROOT/opt/homebrew"
MISE_DIR="${MISE_DATA_DIR:-$HOME/.local/share/mise}"

software_macos() {
  local decl="$1" kind="$2" cmd="$3" entry="$4" short="${1##*/}" v pin
  case "$kind" in
    brew)
      if [[ -d "$HB_PREFIX/Cellar/$short" ]]; then
        v="$(find "$HB_PREFIX/Cellar/$short" -mindepth 1 -maxdepth 1 -exec basename {} \; 2>/dev/null | sort | tail -n1)"
        emit Software "$decl" installed "Homebrew formula ${v:-version unknown}"
      else
        emit Software "$decl" missing "declared in configuration.nix (brews), not in the Homebrew Cellar"
      fi ;;
    cask)
      if [[ -d "$HB_PREFIX/Caskroom/$short" ]]; then
        emit Software "$decl" installed "Homebrew cask"
      else
        emit Software "$decl" missing "declared in configuration.nix (casks), not in the Caskroom"
      fi ;;
    native)
      if [[ -x "$HOME/.local/bin/$cmd" ]]; then
        emit Software "$decl" installed "native installer in ~/.local/bin"
      else
        emit Software "$decl" missing "bootstrap.sh installs it into ~/.local/bin"
      fi ;;
    npm)
      v="$(npm_installed_version "$decl")"; pin="$(npm_pin "$entry")"
      if [[ -z "$v" ]]; then
        emit Software "$decl" missing "listed in home/npm-globals.txt, not in the npm prefix"
      elif [[ -n "$pin" && "$v" != "$pin" ]]; then
        emit Software "$decl" warn "npm $v, pinned to $pin"
      else
        emit Software "$decl" installed "npm $v"
      fi ;;
  esac
}

software_omarchy() {
  local decl="$1" kind="$2" cmd="$3" entry="$4" omarchy="$5" packages="$6" note="$7"
  local p v r found="" repo=""
  if [[ "$packages" != - && "$omarchy" != add-mise ]]; then
    for p in $(tr '|' ' ' <<<"$packages"); do
      v="$(pkg_version "$p")"
      if [[ -n "$v" ]]; then found="$p $v"; break; fi
      if [[ -z "$repo" ]]; then
        r="$(pkg_repo "$p")"
        [[ -n "$r" ]] && repo="$p in [$r]"
      fi
    done
  fi
  local nn=""; [[ "$note" != - ]] && nn="; $note"
  case "$omarchy" in
    default|add-pacman|add-agent)
      if [[ -n "$found" ]]; then
        emit Software "$decl" installed "${omarchy/#add-*/added} package $found$nn"
        if [[ "$kind" == npm && -n "$(npm_installed_version "$decl")" ]]; then
          emit Software "$decl" warn "a second copy is in the npm prefix; Omarchy's package should be the only one"
        fi
      elif [[ -n "$repo" ]]; then
        emit Software "$decl" available "$repo, not installed$nn"
      elif [[ "$SYNC_STATE" != present ]]; then
        emit Software "$decl" unknown "$packages not installed; no local package index to say whether it is available"
      else
        emit Software "$decl" unknown "$packages not installed and not in the local package index$nn"
      fi ;;
    alternative)
      if [[ -n "$found" ]]; then
        emit Software "$decl" alternative "$found$nn"
      elif [[ "$packages" == - ]]; then
        emit Software "$decl" alternative "${note}"
      else
        emit Software "$decl" alternative "$packages not installed$nn"
      fi ;;
    add-aur|add-recipe)
      if [[ -n "$found" ]]; then
        emit Software "$decl" installed "added package $found$nn"
      else
        emit Software "$decl" missing "$packages not installed$nn"
      fi ;;
    add-mise)
      v="$(find "$MISE_DIR/installs/$packages" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; 2>/dev/null | sort | tail -n1)"
      if [[ -n "$v" ]]; then emit Software "$decl" installed "mise $packages $v$nn"
      else emit Software "$decl" missing "mise $packages not installed$nn"
      fi ;;
    add-npm)
      local pin
      v="$(npm_installed_version "$decl")"; pin="$(npm_pin "$entry")"
      if [[ -z "$v" ]]; then emit Software "$decl" missing "from home/npm-globals.txt; not in the npm prefix"
      elif [[ -n "$pin" && "$v" != "$pin" ]]; then emit Software "$decl" warn "npm $v, pinned to $pin"
      else emit Software "$decl" installed "npm $v"
      fi ;;
    web-or-mac)
      emit Software "$decl" n/a "$note" ;;
    *)
      emit Software "$decl" unknown "unrecognized treatment '$omarchy' in platforms/omarchy/packages.tsv" ;;
  esac
}

report_software() {
  [[ "$EDITION" == macos || "$EDITION" == current || "$EDITION" == ambiguous || "$EDITION" == legacy ]] || return 0
  local decl kind entry row cmd omarchy packages note
  while IFS="$TAB" read -r decl kind entry; do
    [[ -n "$decl" ]] || continue
    row="$(map_row "$decl")"
    if [[ -z "$row" ]]; then
      emit Software "$decl" unknown "declared for the Mac ($kind) but has no row in platforms/omarchy/packages.tsv"
      continue
    fi
    IFS="$TAB" read -r _ _ cmd omarchy packages note <<<"$row"
    if [[ "$OS_KIND" == macos ]]; then
      software_macos "$decl" "$kind" "$cmd" "$entry"
    else
      software_omarchy "$decl" "$kind" "$cmd" "$entry" "$omarchy" "$packages" "$note"
    fi
    [[ "$cmd" != - ]] && report_executable "$decl" "$kind" "$cmd" "$omarchy" "$packages"
  done <<<"$DECLARATIONS"

  # Rows left behind after a declaration was removed on the Mac side.
  local d
  while IFS= read -r d; do
    awk -F'\t' -v d="$d" '$1 == d { f = 1 } END { exit !f }' <<<"$DECLARATIONS" ||
      emit Software "$d" unknown "row in platforms/omarchy/packages.tsv has no Mac declaration"
  done < <(awk -F'\t' '!/^#/ && NF { print $1 }' "$MAP")

  local skill
  while IFS= read -r skill; do
    skill="${skill##* }"
    if [[ -e "$HOME/.agents/skills/$skill" ]]; then
      emit Software "skill:$skill" installed "~/.agents/skills/$skill"
    else
      emit Software "skill:$skill" missing "from home/agent-skills.txt"
    fi
  done < <(list_entries "$DOTFILES_DIR/home/agent-skills.txt" | awk '{ print $NF }')
}

# ── Runtime pins ──────────────────────────────────────────────────────────────

# key = "value" lines of a TOML [tools] table; enough for mise's config files.
mise_tools() {
  awk '
    /^[[:space:]]*\[/ { inside = ($0 ~ /^[[:space:]]*\[tools\][[:space:]]*$/); next }
    inside && /=/ {
      key = $0; sub(/[[:space:]]*=.*/, "", key); gsub(/[" \t]/, "", key)
      val = $0; sub(/^[^=]*=[[:space:]]*/, "", val); sub(/[[:space:]]*#.*/, "", val)
      print key "\t" val
    }' "$1"
}

mise_name() { case "$1" in nodejs) echo node ;; golang) echo go ;; *) echo "$1" ;; esac; }

report_runtimes() {
  local pins="$DOTFILES_DIR/home/.tool-versions" lang ver
  [[ -r "$pins" ]] || { emit Runtimes .tool-versions unknown "home/.tool-versions unreadable"; return; }
  local asdf_dir="${ASDF_DATA_DIR:-$HOME/.asdf}" mise_dir="$MISE_DIR"
  local configs="" c
  for c in "$ROOT"/etc/mise/conf.d/*.toml "$ROOT/etc/mise/config.toml" "$HOME/.config/mise/config.toml" "$HOME/.mise.toml"; do
    [[ -r "$c" ]] && configs="$configs$c"$'\n'
  done
  while read -r lang ver _; do
    [[ -n "$lang" && "$lang" != \#* ]] || continue
    local tool; tool="$(mise_name "$lang")"
    if [[ "$OS_KIND" == macos ]]; then
      if [[ -d "$asdf_dir/installs/$lang/$ver" ]]; then
        emit Runtimes "$lang" installed "$ver via asdf"
      else
        emit Runtimes "$lang" missing "$ver pinned; not in asdf's installs"
      fi
    elif [[ "$OS_KIND" == linux ]]; then
      if [[ -d "$mise_dir/installs/$tool/$ver" || -d "$mise_dir/installs/$lang/$ver" ]]; then
        emit Runtimes "$lang" installed "$ver via mise ($tool)"
      else
        local note=""
        [[ "$lang" == java ]] && note="; check mise spells this vendor build the same way"
        emit Runtimes "$lang" missing "$ver pinned; not in mise's installs$note"
      fi
    fi
    # A mise config that also names the tool can win over the home pin.
    while IFS= read -r c; do
      [[ -n "$c" ]] || continue
      local declared
      declared="$(mise_tools "$c" | awk -F'\t' -v a="$tool" -v b="$lang" '$1 == a || $1 == b { print $2; exit }')"
      [[ -n "$declared" ]] || continue
      if [[ "$(tr -d '"' <<<"$declared")" == "$ver" ]]; then
        emit Runtimes "$lang" ok "$c also pins $ver"
      else
        emit Runtimes "$lang" conflict "$c declares $tool = $declared, home/.tool-versions pins $ver; the effective version needs a live mise check"
      fi
    done <<<"$configs"
  done <"$pins"
  if [[ "$OS_KIND" == linux && -d "$asdf_dir/installs" ]]; then
    emit Runtimes asdf warn "an asdf data folder exists ($asdf_dir); Omarchy uses mise"
  fi
}

# ── Config and agent links ────────────────────────────────────────────────────

mac_only_link() {
  case "$1" in
    .baby-menu/*|.config/linearmouse/*|.config/wezterm|Documents/*) return 0 ;;
  esac
  return 1
}

# On Omarchy these are merged into Omarchy's own files instead of linked,
# because Omarchy keeps writing to them (theme sync, agent hooks, its
# migrations). A file counts as merged when ./rebuild.sh would leave it as it
# is, using the same functions it writes with. Returns 1 for any other path.
report_merged() {
  local rel="$1" file merged what
  case "$rel" in
    .config/ghostty)
      if [[ -z "$(pkg_version ghostty)" ]]; then
        emit Links "~/$rel" n/a "Ghostty is not installed"; return 0
      fi
      file="$HOME/.config/ghostty/config"; what="ends by loading home/.config/ghostty/shared.conf"
      merged="$(settings_append "$file" "$SETTINGS_GHOSTTY_BLOCK")" ;;
    .config/herdr)
      file="$HOME/.config/herdr/config.toml"; what="config.toml has the personal [keys] and settings over Omarchy's"
      merged="$(settings_herdr "$file" "$DOTFILES_DIR/home/.config/herdr/config.toml" 2>&1)" ||
        { emit Links "~/$rel" conflict "config.toml cannot be merged: ${merged##*: }"; return 0; } ;;
    .claude/settings.json)
      if ! command -v jq >/dev/null 2>&1; then
        emit Links "~/$rel" unknown "jq is not installed, so the merge cannot be compared"; return 0
      fi
      file="$HOME/.claude/settings.json"; what="home/.claude/settings.json merged over Omarchy's"
      merged="$(settings_claude "$file" "$DOTFILES_DIR/home/.claude/settings.json" 2>/dev/null)" ||
        { emit Links "~/$rel" conflict "not valid JSON, so it cannot be merged"; return 0; } ;;
    .config/git/config)
      file="$HOME/.config/git/config"; what="includes home/.config/git/delta.gitconfig"
      merged="$(settings_append "$file" "$SETTINGS_GIT_BLOCK")" ;;
    .bashrc)
      file="$HOME/.bashrc"; what="sources platforms/omarchy/bashrc"
      merged="$(settings_append "$file" "$SETTINGS_BASHRC_BLOCK")" ;;
    *) return 1 ;;
  esac
  if [[ -f "$file" && "$merged" == "$(cat "$file")" ]]; then
    emit Links "~/$rel" ok "merged: $what"
  else
    emit Links "~/$rel" missing "./rebuild.sh merges the personal settings into Omarchy's file"
  fi
}

# home.nix links Antigravity's rules at ~/.gemini/AGENTS.md; Omarchy's
# omarchy-agent-instructions links them at ~/.gemini/config/AGENTS.md instead.
# Antigravity reads both and adds them up, so a second link would load the
# rules twice: on Omarchy the Mac's path counts as covered when Omarchy's leads
# to home/AGENTS.md. Returns 1, reporting nothing, for any other path, or when
# Omarchy's link leads to neither home/AGENTS.md nor ~/.agents/AGENTS.md.
report_omarchy_agy_rules() {
  local rel="$1" via="$HOME/.gemini/config/AGENTS.md" real
  [[ "$rel" == .gemini/AGENTS.md && -L "$via" ]] || return 1
  real="$(canonical "$via")"
  if [[ "$real" == "$DOTFILES_DIR/home/AGENTS.md" ]]; then
    emit Links "~/$rel" ok "Antigravity also reads Omarchy's ~/.gemini/config/AGENTS.md, which links into the checkout ($real)"
  elif [[ -e "$real" && "$real" == "$(canonical "$HOME/.agents/AGENTS.md")" ]]; then
    emit Links "~/$rel" info "Antigravity also reads Omarchy's ~/.gemini/config/AGENTS.md, linked to ~/.agents/AGENTS.md; it reaches home/AGENTS.md once that does"
  else
    return 1
  fi
}

OTHER_CHECKOUT=""
report_links() {
  [[ "$OS_KIND" == macos || "$OS_KIND" == linux ]] || return 0
  if [[ -e "$HOME/.dotfiles" ]]; then
    OTHER_CHECKOUT="$(cd -P "$HOME/.dotfiles" 2>/dev/null && pwd -P)"
    [[ "$OTHER_CHECKOUT" == "$DOTFILES_DIR" ]] && OTHER_CHECKOUT=""
  fi
  local rel p real
  local links
  links="$(sed -n -E 's/^[[:space:]]*home\.file\."([^"]+)"\.source.*/\1/p' "$DOTFILES_DIR/home.nix")"
  # Omarchy points each agent's instructions at ~/.agents/AGENTS.md; then
  # platforms/omarchy/rebuild.sh's mise tools, Omarchy's post-update hook, and
  # the two Omarchy files the personal settings are merged into.
  if [[ "$OS_KIND" == linux ]]; then
    links="$links"$'\n'".agents/AGENTS.md"$'\n'".config/mise/conf.d/dotfiles.toml"$'\n'".config/omarchy/hooks/post-update.d/dotfiles"
    links="$links"$'\n'".config/git/config"$'\n'".bashrc"
    # shellcheck source=platforms/omarchy/settings.sh
    source "$DOTFILES_DIR/platforms/omarchy/settings.sh"
  fi
  while IFS= read -r rel; do
    [[ -n "$rel" ]] || continue
    p="$HOME/$rel"
    if [[ "$OS_KIND" == linux ]] && mac_only_link "$rel"; then
      if [[ -e "$p" || -L "$p" ]]; then
        emit Links "~/$rel" info "Mac-only link target exists here; left alone"
      else
        emit Links "~/$rel" n/a "Mac-only"
      fi
      continue
    fi
    if [[ "$OS_KIND" == linux ]] && report_merged "$rel"; then
      continue
    fi
    if [[ -L "$p" ]]; then
      real="$(canonical "$p")"
      if under "$real" "$DOTFILES_DIR"; then
        emit Links "~/$rel" ok "links into the checkout ($real)"
      elif [[ -n "$OTHER_CHECKOUT" ]] && under "$real" "$OTHER_CHECKOUT"; then
        emit Links "~/$rel" warn "links into the checkout ~/.dotfiles points at, not the one running this check"
      elif [[ "$OS_KIND" == linux && "$rel" != .agents/AGENTS.md && "$real" == "$(canonical "$HOME/.agents/AGENTS.md")" ]]; then
        emit Links "~/$rel" info "Omarchy links this to ~/.agents/AGENTS.md; home/AGENTS.md would connect there once"
      elif [[ ! -e "$real" ]]; then
        emit Links "~/$rel" conflict "broken link to $real"
      elif [[ "$real" == "$ROOT"/usr/share/omarchy/* || "$real" == *"/.local/share/omarchy/"* ]]; then
        emit Links "~/$rel" conflict "Omarchy-managed link to $real; merge, do not replace"
      else
        emit Links "~/$rel" conflict "links elsewhere: $real"
      fi
    elif [[ -e "$p" ]]; then
      if [[ "$rel" == .agents/AGENTS.md ]]; then
        emit Links "~/$rel" missing "Omarchy's shared agent rules file; ./rebuild.sh links home/AGENTS.md here, keeping a backup of any rules in it"
      elif [[ "$OS_KIND" == linux && "$rel" == .config/nvim && -d "$p" ]]; then
        emit Links "~/$rel" missing "Omarchy's LazyVim folder; ./rebuild.sh moves it to ~/.config/nvim-lazyvim and links home/.config/nvim"
      else
        emit Links "~/$rel" conflict "unmanaged $( [[ -d "$p" ]] && echo folder || echo file ) would be replaced by a link"
      fi
    else
      if [[ "$OS_KIND" == macos ]]; then
        emit Links "~/$rel" missing "home.nix declares this link"
      elif report_omarchy_agy_rules "$rel"; then
        :
      elif [[ "$rel" == .gemini/AGENTS.md ]]; then
        emit Links "~/$rel" missing "not present, and Omarchy's ~/.gemini/config/AGENTS.md, which Antigravity also reads, does not lead to home/AGENTS.md; omarchy agent instructions agy makes that link"
      else
        emit Links "~/$rel" missing "not present yet"
      fi
    fi
  done <<<"$links"

  if [[ -L "$HOME/.dotfiles" ]]; then
    if under "$(canonical "$HOME/.dotfiles")" "$DOTFILES_DIR"; then
      emit Links "~/.dotfiles" ok "points at this checkout"
    else
      emit Links "~/.dotfiles" conflict "points at another checkout: $(canonical "$HOME/.dotfiles")"
    fi
  elif [[ -d "$HOME/.dotfiles" ]]; then
    if [[ "$HOME/.dotfiles" -ef "$DOTFILES_DIR" ]]; then
      emit Links "~/.dotfiles" ok "is this checkout"
    else
      emit Links "~/.dotfiles" conflict "another folder; home.nix expects the checkout here"
    fi
  else
    emit Links "~/.dotfiles" missing "home.nix resolves links through ~/.dotfiles"
  fi
}

# ── Run ───────────────────────────────────────────────────────────────────────

if [[ "$FORMAT" == text ]]; then
  printf 'Dotfiles compatibility check (read-only; nothing is installed or changed)\n'
  [[ -n "$ROOT" || -n "${COMPAT_PATH:-}" ]] && printf 'Simulated: system files come from a fixture root, not this machine.\n'
fi
if [[ ! -r "$MAP" ]]; then
  echo "missing $MAP" >&2; exit 64
fi

detect_platform
detect_omarchy
collect_declarations
if [[ "$EDITION" == not-omarchy || "$EDITION" == unknown ]]; then
  emit Summary software skipped "edition not supported; nothing else is compared"
else
  report_software
  report_runtimes
  report_links
fi
emit Summary path info "executables were looked up on this process's PATH; shell startup files were not read"
emit Summary live-checks unverified "app launches, Docker access, ARM images, browser integration, agent sign-in and 16 KiB-page native code need the running system"

render

case "$EDITION" in
  macos|current) exit 0 ;;
  *) exit 2 ;;
esac

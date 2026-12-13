# tests/fixtures.sh: fixture builders shared by the tests in this folder; sourced.
#
# They write a throwaway machine in Omarchy's and macOS's real on-disk formats:
# pacman's local database (desc and files), sync databases as tar archives,
# pacman.conf and the mirror list, the device-tree compatible list, Homebrew's
# Cellar and npm's prefix. The caller sets REPO, MAP and TAB, and per fixture
# F, ROOT (system root), FHOME (home folder) and STUBS (a folder early on PATH).

# shellcheck shell=bash
# shellcheck disable=SC2016  # stub scripts are written with their $ intact
# shellcheck disable=SC2153  # REPO, MAP, TAB and the fixture paths come from the caller

pin() { awk -v l="$1" '$1 == l { print $2 }' "$REPO/home/.tool-versions"; }
map_col() { awk -F'\t' -v d="$1" -v c="$2" '!/^#/ && $1 == d { print $c }' "$MAP"; }
map_rows() { awk -F'\t' -v t="$1" '!/^#/ && NF && $4 == t' "$MAP"; }

# ── Fixture builders ──────────────────────────────────────────────────────────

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
  local cmd p
  while IFS="$TAB" read -r _ _ cmd _ p _; do
    p="${p%%|*}"
    if [[ "$cmd" == - ]]; then pkg "$p" 1.0-1; else pkg "$p" 1.0-1 "$cmd"; fi
  done < <(map_rows default)
  pkg mise-bin 2026.12.0-1 mise
  pkg hyprland 0.53.0-1 Hyprland
  pkg docker 1:29.1.0-1 docker
}

# Docker access as Omarchy 4.6.1 leaves it: the docker group in /etc/group,
# with the account jdoe in it once Sudoless Docker is on, and the daemon's
# socket. The socket's owner write bit stands for this session's access, so
# the fixture reads the same when the tests run as root. States: sudo
# (Omarchy's default), after-reboot (Sudoless Docker turned on, this session
# started before it) and direct (on and applied).
docker_access_state() {
  local members="" mode=444
  case "$1" in
    after-reboot) members=jdoe ;;
    direct) members=jdoe; mode=644 ;;
  esac
  mkdir -p "$ROOT/etc" "$ROOT/var/run"
  printf 'root:x:0:\nwheel:x:998:jdoe\ndocker:x:973:%s\n' "$members" >"$ROOT/etc/group"
  rm -f "$ROOT/var/run/docker.sock"
  : >"$ROOT/var/run/docker.sock"
  chmod "$mode" "$ROOT/var/run/docker.sock"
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

# A mise tool as mise installs it: the command in the version folder, a
# "latest" link to that folder, and a shim that is a link to the mise binary.
mise_tool() {  # tool version; the command has the tool's name
  local tool="$1" ver="$2" mise="$FHOME/.local/share/mise"
  executable "$mise/installs/$tool/$ver/$tool"
  ln -s "./$ver" "$mise/installs/$tool/latest"
  mkdir -p "$mise/shims"
  ln -s "$ROOT/usr/bin/mise" "$mise/shims/$tool"
}

npm_global() {  # name version
  local d="$FHOME/.local/share/npm-global/lib/node_modules/$1"
  mkdir -p "$d"
  printf '{\n  "name": "%s",\n  "version": "%s"\n}\n' "$1" "$2" >"$d/package.json"
}

# Omarchy's own copies of the files the personal settings are merged into, as
# a new Omarchy 4.6.1 user has them (see tests/omarchy-defaults/README.md),
# plus its LazyVim folder and the header-only shared agent rules file it writes.
omarchy_settings_files() {
  local d="$REPO/tests/omarchy-defaults"
  mkdir -p "$FHOME/.config/ghostty" "$FHOME/.config/herdr" "$FHOME/.config/git" "$FHOME/.config/nvim/lua" "$FHOME/.agents" "$FHOME/.claude"
  cp "$d/ghostty/config" "$FHOME/.config/ghostty/config"
  cp "$d/herdr/config.toml" "$FHOME/.config/herdr/config.toml"
  cp "$d/git/config" "$FHOME/.config/git/config"
  cp "$d/bashrc" "$FHOME/.bashrc"
  cp "$d/claude-settings.json" "$FHOME/.claude/settings.json"
  printf 'require("config.lazy")\n' >"$FHOME/.config/nvim/init.lua"
  printf '%s\n' "<!-- Your instructions for every coding agent. Omarchy links this file into each agent harness (Claude Code, Codex, Pi, OpenCode, and the rest), so what you write here applies to all of them. -->" >"$FHOME/.agents/AGENTS.md"
}

#!/usr/bin/env bash
# platforms/omarchy/update.sh: ./update.sh on Omarchy.
#
# Usage (through ./update.sh, which runs this on Linux):
#   ./update.sh
#
# Makes sure the dotfiles' post-update hook is linked, then runs omarchy
# update. Omarchy updates its packages, the agents, the AUR packages and mise's
# tools; the hook (platforms/omarchy/post-update.sh) then updates the npm
# globals, the agent skills and Infinitary alpha. Nothing here pulls the
# checkout or changes a pin.
#
# omarchy update moves pacman packages only as far as this machine's Omarchy
# channel (stable, rc or edge) holds them, so an app can stay behind its
# maker's release after a successful update. The last section names each
# managed package held back that way: newer on the edge channel, or released by
# its maker with no Omarchy channel packaging it yet. It only reads; it never
# changes the channel or installs anything.

set -uo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=platforms/omarchy/lib.sh
source "$DOTFILES_DIR/platforms/omarchy/lib.sh"

# Packages whose maker publishes Linux builds in a Debian package index, read to
# tell when a release is out that no Omarchy channel has packaged yet:
# package<TAB>maker<TAB>index address, {arch} standing for the Debian architecture.
UPSTREAM_INDEXES="claude-desktop${TAB}Anthropic${TAB}https://downloads.claude.ai/claude-desktop/apt/stable/dists/stable/main/binary-{arch}/Packages"

held() { printf "${Y}  !  ${R}%s\n" "$*"; }

# Pacman packages packages.tsv names that come from Omarchy's channel:
# Omarchy's own, its alternatives, and what rebuild.sh adds with omarchy pkg add
# or omarchy install ai. AUR, mise, npm and recipe rows update on other paths.
managed_packages() {
  map_rows default alternative add-pacman add-agent | cut -f5 | tr '|' '\n' | grep -vx -- '-' | sort -u
}

# Whether version $1 is newer than version $2.
newer() { [[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n1)" == "$1" ]]; }

# edge_upgrades: name<TAB>installed<TAB>edge version for each installed package
# the edge channel has newer. Like checkupdates, it syncs a throwaway copy of
# the package databases under fakeroot, from the edge configuration Omarchy's
# own renderer writes, so /etc/pacman.conf and pacman's databases stay as they
# are and no password is asked. Returns 1 when the edge channel cannot be read.
edge_upgrades() {
  local tmp rc=0
  tmp="$(mktemp -d -t dotfiles-held-back.XXXXXX)" || return 1
  if mkdir -p "$tmp/conf" && omarchy apply pacman --render edge "$tmp/conf" >/dev/null 2>&1 &&
     sed -i "s#^Include = /etc/pacman.d/mirrorlist\$#Include = $tmp/conf/mirrorlist#" "$tmp/conf/pacman.conf" &&
     mkdir -p "$tmp/db" && ln -s /var/lib/pacman/local "$tmp/db/local" &&
     fakeroot -- pacman -Sy --config "$tmp/conf/pacman.conf" --dbpath "$tmp/db" --logfile /dev/null --disable-sandbox-filesystem >/dev/null 2>&1; then
    # pacman -Qu exits 1 when nothing is newer, so its status is not a failure.
    pacman -Qu --config "$tmp/conf/pacman.conf" --dbpath "$tmp/db" 2>/dev/null | awk '$3 == "->" { print $1 "\t" $2 "\t" $4 }'
  else
    rc=1
  fi
  rm -rf "$tmp"
  return "$rc"
}

# upstream_latest <package> <index address>: the newest version of <package>
# the Debian index lists, without its Debian revision.
upstream_latest() {
  curl -fsS --max-time 20 "$2" 2>/dev/null |
    awk -v p="$1" '/^Package:/ { n = $2 } /^Version:/ && n == p { v = $2; sub(/^[0-9]+:/, "", v); sub(/-[^-]*$/, "", v); print v }' |
    sort -V | tail -n1
}

report_held_back() {
  local channel managed edge="" name have new count=0 pkg maker url arch latest installed edge_ver
  channel="$(check_rows Omarchy | awk -F'\t' '$2 == "channel" { split($4, w, " "); print w[1] }')"
  section "Held back by the ${channel:-current} channel"
  managed="$(managed_packages)"

  case "$channel" in
    edge|dev) ;;
    *)
      if edge="$(edge_upgrades)"; then
        while IFS="$TAB" read -r name have new; do
          [[ -n "$name" ]] && grep -qxF -- "$name" <<<"$managed" || continue
          held "$name $have installed; the edge channel has $new"
          count=$((count + 1))
        done <<<"$edge"
      else
        warn "could not read the edge channel to compare against"
      fi ;;
  esac

  case "$(uname -m)" in aarch64) arch=arm64 ;; x86_64) arch=amd64 ;; *) arch="" ;; esac
  while IFS="$TAB" read -r pkg maker url; do
    installed="$(pacman -Q "$pkg" 2>/dev/null | awk '{ print $2 }')"
    [[ -n "$installed" && -n "$arch" ]] || continue
    installed="${installed%-*}"
    latest="$(upstream_latest "$pkg" "${url//\{arch\}/$arch}")"
    if [[ -z "$latest" ]]; then
      warn "could not read $maker's release index for $pkg"
      continue
    fi
    edge_ver="$(awk -F'\t' -v p="$pkg" '$1 == p { v = $3; sub(/-[^-]*$/, "", v); print v }' <<<"$edge")"
    # When the edge channel already has the release, its line above says so.
    if newer "$latest" "$installed" && { [[ -z "$edge_ver" ]] || newer "$latest" "$edge_ver"; }; then
      held "$pkg $installed installed; $maker has released $latest, which no Omarchy channel packages yet"
      count=$((count + 1))
    fi
  done <<<"$UPSTREAM_INDEXES"

  if (( count > 0 )); then
    info "a later omarchy update installs each one once the ${channel:-current} channel has it; see docs/cheatsheets/omarchy-cheatsheet.md (Updates)"
  else
    done_ "no managed package is held back by the channel"
  fi
}

gate

section "Post-update hook"
ensure_dotfiles_link || exit 1
hook_target="$(owned_links | awk -F'\t' -v l="${HOOK_LINK#"$HOME"/}" '$1 == l { print $2 }')"
if link_ok "$HOOK_LINK" "$hook_target"; then
  done_ "hook linked"
else
  link_file "$HOOK_LINK" "$hook_target" || exit 1
fi

section "omarchy update"
omarchy update
status=$?
report_held_back
exit "$status"

#!/usr/bin/env bash
# platforms/omarchy/infinitary-alpha.sh: installs and updates Infinitary's alpha
# channel on Omarchy from its published Arch recipe, the way Infinitary's own
# update notice says to: fetch the recipe, check its SHA-256, makepkg -si.
# Nothing publishes the alpha to the AUR, so omarchy update cannot do this.
#
# Usage:
#   infinitary-alpha.sh install   # only when infinitary-alpha-bin is missing (rebuild.sh)
#   infinitary-alpha.sh update    # when the published alpha recipe changed (post-update.sh)
#
# A recipe whose bytes do not match the builds file's SHA-256, or whose address
# is not under the release's own download folder, is reported and never built.

set -uo pipefail

BUILDS_URL="${INFINITARY_BUILDS_URL:-https://downloads.getinfinitary.com/feeds/infinitary-builds.json}"
DOWNLOADS="https://downloads.getinfinitary.com/releases"
PACKAGE=infinitary-alpha-bin
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/infinitary-alpha.sha256"

MODE="${1:-}"
case "$MODE" in
  install|update) ;;
  *) echo "usage: $0 install|update" >&2; exit 64 ;;
esac

say()  { printf '  →  %s\n' "$*"; }
fail() { printf '  !  Infinitary alpha: %s\n' "$*" >&2; exit 1; }

installed=0
pacman -Q "$PACKAGE" >/dev/null 2>&1 && installed=1
if [[ "$MODE" == install && $installed == 1 ]]; then
  say "Infinitary alpha is already installed"
  exit 0
fi

case "$(uname -m)" in
  aarch64|arm64) chip=arm64 ;;
  x86_64) chip=x64 ;;
  *) fail "no Arch recipe for $(uname -m)" ;;
esac

builds="$(curl -fsSL "$BUILDS_URL")" || fail "could not read the builds file"
read -r version url sha < <(jq -r --arg c "$chip" \
  '.channels.alpha | [.version, .systems.linux[$c].arch.url, .systems.linux[$c].arch.sha256] | map(. // "") | join(" ")' \
  <<<"$builds" 2>/dev/null)
[[ "${version:-}" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-alpha\.[0-9]+)?$ ]] || fail "the builds file names no usable alpha version"
[[ "${sha:-}" =~ ^[0-9a-f]{64}$ ]] || fail "the builds file names no SHA-256 for the $chip recipe"
[[ "${url:-}" == "$DOWNLOADS/v$version/"*.PKGBUILD && "$url" != *..* ]] ||
  fail "the $chip recipe's address is not in the release's download folder; not installed"

if [[ $installed == 1 && -r "$STATE" && "$(cut -d' ' -f1 "$STATE")" == "$sha" ]]; then
  say "Infinitary alpha $version is current"
  exit 0
fi

work="$(mktemp -d)" || fail "no temporary folder"
trap 'rm -rf "$work"' EXIT
curl -fsSL -o "$work/PKGBUILD" "$url" || fail "could not download the recipe"
if command -v sha256sum >/dev/null 2>&1; then
  got="$(sha256sum "$work/PKGBUILD" | cut -d' ' -f1)"
else
  got="$(shasum -a 256 "$work/PKGBUILD" | cut -d' ' -f1)"
fi
[[ "$got" == "$sha" ]] || fail "the downloaded recipe's SHA-256 is $got, the release says $sha; unverified, not installed"

say "Building Infinitary alpha $version from its verified recipe (asks for your password) …"
(cd "$work" && makepkg -si --noconfirm) || fail "makepkg failed"
mkdir -p "$(dirname "$STATE")"
printf '%s %s\n' "$sha" "$version" >"$STATE"
say "Infinitary alpha $version installed"

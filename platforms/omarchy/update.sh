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

set -uo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=platforms/omarchy/lib.sh
source "$DOTFILES_DIR/platforms/omarchy/lib.sh"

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

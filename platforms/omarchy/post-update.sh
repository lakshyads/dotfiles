#!/usr/bin/env bash
# platforms/omarchy/post-update.sh: Omarchy's post-update hook for these
# dotfiles. update.sh links it as ~/.config/omarchy/hooks/post-update.d/dotfiles;
# omarchy update runs it near its end, and a failure there only prints.
#
# It updates what Omarchy's own update cannot see: the npm globals, the agent
# skills and Infinitary alpha. It never pulls the checkout and never edits a
# pin; pinned npm entries stay where home/npm-globals.txt puts them.

set -uo pipefail

# Run through a link, so resolve the checkout from the file the link points at.
DOTFILES_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.." && pwd)"
# shellcheck source=platforms/omarchy/lib.sh
source "$DOTFILES_DIR/platforms/omarchy/lib.sh"

# omarchy update's environment may lack the shell's PATH additions. The
# system folders go last, so they only fill in what PATH does not have.
export NPM_CONFIG_PREFIX="${NPM_CONFIG_PREFIX:-$HOME/.local/share/npm-global}"
export PATH="$NPM_CONFIG_PREFIX/bin:${MISE_DATA_DIR:-$HOME/.local/share/mise}/shims:$HOME/.local/bin:$PATH:/usr/local/bin:/usr/bin:/bin"

gate

status=0
section "Dotfiles: npm globals"
"$DOTFILES_DIR/npm-globals.sh" update || status=1
section "Dotfiles: agent skills"
"$DOTFILES_DIR/agent-skills.sh" update || status=1
section "Dotfiles: Infinitary alpha"
"$DOTFILES_DIR/platforms/omarchy/infinitary-alpha.sh" update || status=1
exit "$status"

#!/usr/bin/env bash
# platforms/omarchy/rebuild.sh: ./rebuild.sh on Omarchy. Installs what
# platforms/omarchy/packages.tsv asks for through Omarchy's own commands, so
# omarchy update keeps it current, and links this checkout's files.
#
# Usage (through ./rebuild.sh, which runs this on Linux):
#   ./rebuild.sh              # install what is missing, link what is not linked
#   ./rebuild.sh --dry-run    # list every action; run and write nothing
#
# Order: the compat-check gate; ~/.dotfiles; one omarchy pkg add for every
# missing package row the local package index lists; omarchy install ai cli
# per missing agent; omarchy pkg aur add; omarchy default editor nvim; links;
# mise install from home (runtime pins and add-mise tools); npm globals; agent
# skills; Infinitary alpha.
# Every step is skipped when the check already reports it done, so a second
# run calls nothing and changes nothing.

set -uo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=platforms/omarchy/lib.sh
source "$DOTFILES_DIR/platforms/omarchy/lib.sh"

DRY=""
case "${1:-}" in
  "") ;;
  --dry-run) DRY=1 ;;
  *) echo "usage: $0 [--dry-run]" >&2; exit 64 ;;
esac

gate

STATUS=0
ACTIONS=0
# act <label> <cmd> [args...]: runs it, or only lists it on a dry run.
act() {
  local label="$1"; shift
  ACTIONS=$((ACTIONS+1))
  if [[ -n "$DRY" ]]; then
    info "would run: $*  ($label)"
    return 0
  fi
  info "$label …"
  if "$@"; then done_ "$label"; else warn "$label failed (exit $?)"; STATUS=1; fi
}

# Rows of these treatments whose declaration the check does not report installed.
not_installed() {
  local decl cmd packages
  while IFS="$TAB" read -r decl _ cmd _ packages _; do
    software_installed "$decl" || printf '%s\t%s\t%s\n' "$decl" "$cmd" "${packages%%|*}"
  done < <(map_rows "$@")
}

section "Checkout"
ensure_dotfiles_link "$DRY" || STATUS=1

section "Packages"
# Omarchy adds them in one pacman transaction, which one unknown name aborts
# whole, so only names the check found in the package index go in.
pkgs=()
while IFS="$TAB" read -r decl _ _; do
  p="$(check_rows Software available | awk -F'\t' -v k="$decl" '$2 == k { split($4, w, " "); print w[1] }')"
  if [[ -n "$p" ]]; then pkgs+=("$p"); else warn "$decl: not in the local package index, so not added; ./verify.sh lists it"; fi
done < <(not_installed default add-pacman)
(( ${#pkgs[@]} )) && act "Add ${#pkgs[@]} packages" omarchy pkg add "${pkgs[@]}"

while IFS="$TAB" read -r _ agent _; do
  act "Install the $agent agent" omarchy install ai cli "$agent"
done < <(not_installed add-agent)

aur=()
while IFS="$TAB" read -r _ _ p; do aur+=("$p"); done < <(not_installed add-aur)
(( ${#aur[@]} )) && act "Add ${#aur[@]} AUR packages" omarchy pkg aur add "${aur[@]}"

editor=""
[[ -r "$HOME/.local/state/omarchy/defaults/editor" ]] && read -r editor <"$HOME/.local/state/omarchy/defaults/editor"
[[ "$editor" == nvim ]] || act "Make Neovim the default editor" omarchy default editor nvim

section "Links"
while IFS="$TAB" read -r rel target; do
  link_ok "$HOME/$rel" "$target" && continue
  ACTIONS=$((ACTIONS+1))
  link_file "$HOME/$rel" "$target" "$DRY" || STATUS=1
done < <(owned_links)

section "Runtimes and mise tools"
# ~/.tool-versions holds the pins and conf.d/dotfiles.toml the add-mise tools;
# mise install run from home reads both.
if [[ -n "$(check_rows Runtimes missing)" || -n "$(not_installed add-mise)" ]]; then
  # shellcheck disable=SC2016  # $HOME expands in the child shell
  act "Install runtime pins and mise tools" bash -c 'cd "$HOME" && mise install'
fi

section "npm globals and agent skills"
if awk -F'\t' '$1 == "Software" && $3 != "installed"' <<<"$CHECK_TSV" | cut -f2 | grep -qFxf <(map_rows add-npm | cut -f1); then
  act "Install npm globals" "$DOTFILES_DIR/npm-globals.sh" sync
fi
if [[ -n "$(check_rows Software missing | awk -F'\t' '$2 ~ /^skill:/')" ]]; then
  act "Install agent skills" "$DOTFILES_DIR/agent-skills.sh" sync
fi

section "Infinitary alpha"
if [[ -n "$(not_installed add-recipe)" ]]; then
  act "Install Infinitary alpha" "$DOTFILES_DIR/platforms/omarchy/infinitary-alpha.sh" install
fi

echo
if (( ACTIONS == 0 )); then
  done_ "Nothing to do: everything packages.tsv and the links ask for is in place."
elif [[ -n "$DRY" ]]; then
  info "$ACTIONS actions listed; nothing was run or changed."
elif (( STATUS != 0 )); then
  warn "Some steps failed; fix them and re-run ./rebuild.sh."
else
  done_ "Done. ./verify.sh reports what is still missing."
fi
exit "$STATUS"

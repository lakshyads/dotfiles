#!/usr/bin/env bash
# platforms/omarchy/rebuild.sh: ./rebuild.sh on Omarchy. Installs what
# platforms/omarchy/packages.tsv asks for through Omarchy's own commands, so
# omarchy update keeps it current, links this checkout's files and merges the
# personal settings into the files Omarchy keeps writing to.
#
# Usage (through ./rebuild.sh, which runs this on Linux):
#   ./rebuild.sh              # install what is missing, link what is not linked,
#                             # merge the personal settings into Omarchy's files
#   ./rebuild.sh --dry-run    # list every action; run and write nothing
#
# Order: the compat-check gate; ~/.dotfiles; one omarchy pkg add for every
# missing package row the local package index lists; omarchy install ai cli
# per missing agent; omarchy pkg aur add; omarchy default editor nvim; links;
# the gate again when this run installed anything; the personal settings merged
# into Omarchy's own files (settings.sh), each kept once as
# <file>.omarchy-default before its first change; mise install from home (runtime pins and add-mise tools); npm globals; agent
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
  if [[ "$rel" == .config/nvim ]] && lazyvim_aside_pending; then
    if [[ -n "$DRY" ]]; then
      info "would move ~/.config/nvim to ~/.config/nvim-lazyvim and link it to ${target/#"$HOME"/\~}"
      continue
    fi
    mv "$HOME/.config/nvim" "$HOME/.config/nvim-lazyvim" || { warn "could not move ~/.config/nvim aside"; STATUS=1; continue; }
    warn "moved Omarchy's LazyVim config to ~/.config/nvim-lazyvim"
  elif [[ "$rel" == .agents/AGENTS.md ]] && rules_file_blank "$HOME/$rel"; then
    if [[ -n "$DRY" ]]; then
      info "would replace Omarchy's empty ~/$rel with a link to ${target/#"$HOME"/\~}"
      continue
    fi
    rm "$HOME/$rel" || { warn "could not replace ~/$rel"; STATUS=1; continue; }
  fi
  link_file "$HOME/$rel" "$target" "$DRY" || STATUS=1
done < <(owned_links)

section "Settings"
# Packages this run added, such as Ghostty, count from here on.
[[ -z "$DRY" ]] && (( ACTIONS > 0 )) && gate
# shellcheck source=platforms/omarchy/settings.sh
source "$DOTFILES_DIR/platforms/omarchy/settings.sh"

# merge <file> <backup: yes|no> <command> [args...]: makes the file what the
# command prints. Unchanged files are not touched. Before the first change to
# a file Omarchy made, its content is kept once as <file>.omarchy-default,
# which later runs never overwrite.
merge() {
  local file="$1" backup="$2" tmp; shift 2
  local shown="${file/#"$HOME"/\~}"
  tmp="$(mktemp)" || { warn "$shown: no temporary file"; STATUS=1; return; }
  if ! "$@" >"$tmp"; then
    warn "$shown: could not merge; left as it is"; STATUS=1; rm -f "$tmp"; return
  fi
  if [[ -f "$file" && "$(cksum <"$tmp")" == "$(cksum <"$file")" ]]; then rm -f "$tmp"; return; fi
  ACTIONS=$((ACTIONS+1))
  if [[ -n "$DRY" ]]; then info "would merge the personal settings into $shown"; rm -f "$tmp"; return; fi
  if [[ "$backup" == yes && -e "$file" && ! -e "$file.omarchy-default" ]]; then
    if ! cp -p "$file" "$file.omarchy-default"; then
      warn "$shown: could not keep Omarchy's copy; left as it is"; STATUS=1; rm -f "$tmp"; return
    fi
    info "kept Omarchy's $shown as $(basename "$file").omarchy-default"
  fi
  # Written beside the file and moved over it, so a failure leaves the old one.
  if mkdir -p "$(dirname "$file")" && cp "$tmp" "$file.dotfiles-new" && mv -f "$file.dotfiles-new" "$file"; then
    done_ "merged the personal settings into $shown"
  else
    warn "$shown: could not write"; STATUS=1; rm -f "$file.dotfiles-new"
  fi
  rm -f "$tmp"
}

if software_installed ghostty; then
  merge "$HOME/.config/ghostty/config" yes settings_append "$HOME/.config/ghostty/config" "$SETTINGS_GHOSTTY_BLOCK"
fi
merge "$HOME/.claude/settings.json" yes settings_claude "$HOME/.claude/settings.json" "$DOTFILES_DIR/home/.claude/settings.json"
merge "$HOME/.config/herdr/config.toml" yes settings_herdr "$HOME/.config/herdr/config.toml" "$DOTFILES_DIR/home/.config/herdr/config.toml"
merge "$HOME/.config/git/config" yes settings_append "$HOME/.config/git/config" "$SETTINGS_GIT_BLOCK"
merge "$HOME/.bashrc" yes settings_append "$HOME/.bashrc" "$SETTINGS_BASHRC_BLOCK"
merge "$SETTINGS_ALIASES" no settings_aliases "$DOTFILES_DIR/home.nix"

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
  done_ "Nothing to do: everything packages.tsv, the links and the settings merges ask for is in place."
elif [[ -n "$DRY" ]]; then
  info "$ACTIONS actions listed; nothing was run or changed."
elif (( STATUS != 0 )); then
  warn "Some steps failed; fix them and re-run ./rebuild.sh."
else
  done_ "Done. ./verify.sh reports what is still missing."
fi
exit "$STATUS"

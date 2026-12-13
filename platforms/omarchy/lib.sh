# platforms/omarchy/lib.sh: shared by the Omarchy scripts beside it; sourced, never run.
#
# The callers set DOTFILES_DIR to the checkout before sourcing this file.

# shellcheck shell=bash
# shellcheck disable=SC2034  # TAB and the colors are used by the scripts that source this

TAB=$'\t'
MAP="$DOTFILES_DIR/platforms/omarchy/packages.tsv"
HOOK_LINK="$HOME/.config/omarchy/hooks/post-update.d/dotfiles"

if [[ -t 1 ]]; then
  G=$'\033[0;32m' Y=$'\033[0;33m' B=$'\033[0;34m' RED=$'\033[0;31m'
  C=$'\033[0;36m' W=$'\033[1m' R=$'\033[0m'
else
  G='' Y='' B='' RED='' C='' W='' R=''
fi
info()    { printf "${B}  →  ${R}%s\n" "$*"; }
done_()   { printf "${G}  ✓  ${R}%s\n" "$*"; }
warn()    { printf "${Y}  !  ${R}%s\n" "$*" >&2; }
section() { printf "\n${W}${C}━━  %s${R}\n" "$*"; }

# Runs ./compat-check.sh and keeps its TSV in CHECK_TSV. Anything but exit 0
# (a legacy, ambiguous or unsupported edition) stops the caller before it
# changes anything, with the check's exit code.
gate() {
  local rc=0
  CHECK_TSV="$("$DOTFILES_DIR/compat-check.sh" --tsv)" || rc=$?
  if (( rc != 0 )); then
    printf "${RED}  ✗  ${R}%s\n" "compat-check.sh exited $rc; nothing was changed." >&2
    awk -F'\t' '$1 == "Omarchy" && $2 == "edition" { print "     edition: " $3 ": " $4 }' <<<"$CHECK_TSV" >&2
    echo "     Run ./compat-check.sh for the full report." >&2
    exit "$rc"
  fi
}

# check_rows <section> [status...]: section<TAB>key<TAB>status<TAB>detail lines from the gate's TSV.
check_rows() {
  local section="$1"; shift
  awk -F'\t' -v s="$section" -v want=" $* " '$1 == s && (want == "  " || index(want, " " $3 " "))' <<<"$CHECK_TSV"
}

# map_rows <treatment...>: packages.tsv rows with one of these treatments.
map_rows() {
  awk -F'\t' -v want=" $* " '!/^#/ && NF && index(want, " " $4 " ")' "$MAP"
}

# Whether the gate's report counts a declaration as installed.
software_installed() {
  awk -F'\t' -v k="$1" '$1 == "Software" && $2 == k && $3 == "installed" { f = 1 } END { exit !f }' <<<"$CHECK_TSV"
}

# Every link the Omarchy setup owns, as path-under-home<TAB>target. Targets go
# through ~/.dotfiles, as home.nix's do, so moving the checkout means moving
# one link. ~/.dotfiles itself is handled first by ensure_dotfiles_link.
owned_links() {
  local skill dir
  printf '%s\t%s\n' .tool-versions "$HOME/.dotfiles/home/.tool-versions"
  printf '%s\t%s\n' .config/mise/conf.d/dotfiles.toml "$HOME/.dotfiles/platforms/omarchy/mise.toml"
  printf '%s\t%s\n' .claude/statusline-command.sh "$HOME/.dotfiles/home/.claude/statusline-command.sh"
  for skill in "$DOTFILES_DIR"/home/skills/*/; do
    skill="$(basename "$skill")"
    for dir in .agents/skills .claude/skills .gemini/config/skills; do
      printf '%s\t%s\n' "$dir/$skill" "$HOME/.dotfiles/home/skills/$skill"
    done
  done
  printf '%s\t%s\n' "${HOOK_LINK#"$HOME"/}" "$HOME/.dotfiles/platforms/omarchy/post-update.sh"
}

link_ok() { [[ -L "$1" && "$(readlink "$1")" == "$2" ]]; }

# link_file <path> <target> [dry-run]: makes path a link to target. Whatever is
# in the way - a file, a folder or another link - is moved aside to
# <path>.backup-<time> first, never deleted. Prints what it did; silent when
# the link is already right.
link_file() {
  local path="$1" target="$2" dry="${3:-}" backup
  link_ok "$path" "$target" && return 0
  if [[ -e "$path" || -L "$path" ]]; then
    backup="$path.backup-$(date +%Y%m%d-%H%M%S)"
    if [[ -n "$dry" ]]; then
      info "would move ${path/#"$HOME"/\~} to $(basename "$backup") and link it to ${target/#"$HOME"/\~}"
      return 0
    fi
    mv "$path" "$backup" || { warn "could not move ${path/#"$HOME"/\~} aside"; return 1; }
    warn "moved ${path/#"$HOME"/\~} to $(basename "$backup")"
  elif [[ -n "$dry" ]]; then
    info "would link ${path/#"$HOME"/\~} to ${target/#"$HOME"/\~}"
    return 0
  fi
  if ! { mkdir -p "$(dirname "$path")" && ln -sn "$target" "$path"; }; then
    warn "could not link ${path/#"$HOME"/\~}"
    return 1
  fi
  done_ "linked ${path/#"$HOME"/\~}"
}

# ~/.dotfiles must be this checkout: every other link goes through it.
ensure_dotfiles_link() {
  local dry="${1:-}"
  if [[ -e "$HOME/.dotfiles" && ! -L "$HOME/.dotfiles" && "$HOME/.dotfiles" -ef "$DOTFILES_DIR" ]]; then
    return 0
  fi
  if [[ -L "$HOME/.dotfiles" ]] && [[ "$(cd -P "$HOME/.dotfiles" 2>/dev/null && pwd -P)" == "$(cd -P "$DOTFILES_DIR" && pwd -P)" ]]; then
    return 0
  fi
  link_file "$HOME/.dotfiles" "$DOTFILES_DIR" "$dry"
}

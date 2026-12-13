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
# ~/.agents/AGENTS.md is the file Omarchy links every agent's rules to, so
# linking it to home/AGENTS.md reaches them all.
owned_links() {
  local skill dir
  printf '%s\t%s\n' .tool-versions "$HOME/.dotfiles/home/.tool-versions"
  printf '%s\t%s\n' .config/mise/conf.d/dotfiles.toml "$HOME/.dotfiles/platforms/omarchy/mise.toml"
  printf '%s\t%s\n' .claude/statusline-command.sh "$HOME/.dotfiles/home/.claude/statusline-command.sh"
  printf '%s\t%s\n' .config/nvim "$HOME/.dotfiles/home/.config/nvim"
  printf '%s\t%s\n' .agents/AGENTS.md "$HOME/.dotfiles/home/AGENTS.md"
  for skill in "$DOTFILES_DIR"/home/skills/*/; do
    skill="$(basename "$skill")"
    for dir in .agents/skills .claude/skills .gemini/config/skills; do
      printf '%s\t%s\n' "$dir/$skill" "$HOME/.dotfiles/home/skills/$skill"
    done
  done
  printf '%s\t%s\n' "${HOOK_LINK#"$HOME"/}" "$HOME/.dotfiles/platforms/omarchy/post-update.sh"
}

link_ok() { [[ -L "$1" && "$(readlink "$1")" == "$2" ]]; }

# Whether the gate's report found a docker command on PATH.
docker_on_path() {
  awk -F'\t' '$1 == "Executables" && $2 == "docker" { f = 1 } END { exit !f }' <<<"$CHECK_TSV"
}

# docker_access: how this account reaches the Docker daemon, as Omarchy's own
# `omarchy sudo docker` answers it. Omarchy leaves accounts out of the docker
# group, which can act as root without a password, and Sudoless Docker (Setup >
# Security) adds the account; the new group applies only after a reboot, so
# the two questions differ in between. Prints one of: direct (docker works
# without sudo), after-reboot (Sudoless Docker is on for the account, not yet
# for this session), sudo (Omarchy's default) or unknown (no such command).
docker_access() {
  local now configured
  omarchy sudo docker >/dev/null 2>&1; now=$?
  case "$now" in
    1) echo direct; return ;;
    0) ;;
    *) echo unknown; return ;;
  esac
  omarchy sudo docker --configured >/dev/null 2>&1; configured=$?
  case "$configured" in
    0) echo sudo ;;
    1) echo after-reboot ;;
    *) echo unknown ;;
  esac
}

# Omarchy's command behind the menu's Setup > Security > Sudoless Docker.
SUDOLESS_DOCKER_CMD="omarchy setup security sudoless docker"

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

# The header comment Omarchy writes into a new ~/.agents/AGENTS.md
# (omarchy-agent-instructions). A file holding only that, or nothing, has no
# rules of anyone's to keep, so it is replaced without a backup.
OMARCHY_RULES_HEADER="<!-- Your instructions for every coding agent. Omarchy links this file into each agent harness (Claude Code, Codex, Pi, OpenCode, and the rest), so what you write here applies to all of them. -->"
rules_file_blank() {
  [[ -f "$1" && ! -L "$1" ]] || return 1
  [[ -z "$(tr -d '[:space:]' <"$1")" || "$(<"$1")" == "$OMARCHY_RULES_HEADER" ]]
}

# Omarchy's LazyVim config is a real folder at ~/.config/nvim. It is moved
# whole to ~/.config/nvim-lazyvim, where NVIM_APPNAME=nvim-lazyvim nvim still
# opens it, instead of to a timestamped backup.
lazyvim_aside_pending() {
  [[ -d "$HOME/.config/nvim" && ! -L "$HOME/.config/nvim" && ! -e "$HOME/.config/nvim-lazyvim" && ! -L "$HOME/.config/nvim-lazyvim" ]]
}

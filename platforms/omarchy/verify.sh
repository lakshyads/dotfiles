#!/usr/bin/env bash
# platforms/omarchy/verify.sh: ./verify.sh on Omarchy.
#
# Usage (through ./verify.sh, which runs this on Linux):
#   ./verify.sh
#
# Reads ./compat-check.sh --tsv and fails on what this setup owns and finds
# wrong: a package row, agent, mise tool, npm global, skill or runtime pin that
# is missing, a link rebuild.sh makes that is missing or in conflict, and any
# command another copy conflicts with or shadows, and an Omarchy file whose
# personal settings are not merged in. Alternatives, web-or-mac rows and the
# agent rule links Omarchy makes itself are shown, never failed. So is how
# docker is reached, as `omarchy sudo docker` answers it; through sudo,
# Omarchy's default and this setup's, is information, not a warning.
# Exit 0 when nothing fails, 1 otherwise, or the check's own exit code when the
# edition is not a current Omarchy.

set -uo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=platforms/omarchy/lib.sh
source "$DOTFILES_DIR/platforms/omarchy/lib.sh"

gate

PASS=0; FAIL=0; WARN=0
FAILURES=()
pass() { printf "${G}  ✓${R}  %s\n" "$*"; PASS=$((PASS+1)); }
fail() { printf "${RED}  ✗${R}  %s\n" "$*"; FAIL=$((FAIL+1)); FAILURES+=("$*"); }
note() { printf "${Y}  !${R}  %s\n" "$*"; WARN=$((WARN+1)); }

# The Omarchy files rebuild.sh merges the personal settings into, as the check names them.
# shellcheck disable=SC2088  # the tildes are row names, never paths
MERGED_ROWS="~/.config/ghostty ~/.config/herdr ~/.claude/settings.json ~/.config/git/config ~/.bashrc"
owned_treatments=" default add-pacman add-agent add-aur add-mise add-recipe add-npm "
treatment_of() { awk -F'\t' -v d="$1" '!/^#/ && $1 == d { print $4; exit }' "$MAP"; }

section "Software"
while IFS="$TAB" read -r _ key status detail; do
  t="$(treatment_of "$key")"
  [[ "$key" == skill:* ]] && t=add-npm
  case "$status" in
    installed) pass "$key: $detail" ;;
    missing|available|unknown)
      if [[ "$owned_treatments" == *" $t "* ]]; then fail "$key: $status, $detail"; else note "$key: $status, $detail"; fi ;;
    warn) note "$key: $detail" ;;
    *) printf '     %s: %s, %s\n' "$key" "$status" "$detail" ;;
  esac
done < <(check_rows Software)

section "Commands"
while IFS="$TAB" read -r _ key status detail; do
  case "$status" in
    ok) pass "$key: $detail" ;;
    *) fail "$key: $status, $detail" ;;
  esac
done < <(check_rows Executables)

section "Runtimes"
while IFS="$TAB" read -r _ key status detail; do
  case "$status" in
    installed|ok) pass "$key: $detail" ;;
    missing|conflict) fail "$key: $status, $detail" ;;
    *) note "$key: $detail" ;;
  esac
done < <(check_rows Runtimes)

section "Links"
owned=" ~/.dotfiles $(owned_links | cut -f1 | sed 's#^#~/#' | tr '\n' ' ') $MERGED_ROWS "
while IFS="$TAB" read -r _ key status detail; do
  if [[ "$owned" == *" $key "* ]]; then
    case "$status" in
      ok) pass "$key${detail:+: $detail}" ;;
      n/a) ;;
      *) fail "$key: $status, $detail" ;;
    esac
  else
    case "$status" in
      ok|n/a) ;;
      *) note "$key: $status, $detail" ;;
    esac
  fi
done < <(check_rows Links)

# docker on PATH is not docker you can use: the Commands row passes either way.
# This setup keeps Omarchy's default, docker through sudo, so needing sudo is
# not a warning. Sudoless Docker, which supabase start needs, stays the
# person's own choice, made with their password and a reboot.
if docker_on_path; then
  section "Docker"
  case "$(docker_access)" in
    direct) pass "docker: runs without sudo (Sudoless Docker is on)" ;;
    after-reboot) note "docker: Sudoless Docker is on for your account; reboot to use docker without sudo" ;;
    sudo) info "docker: runs with sudo (Omarchy's default, kept here): sudo docker, sudo docker compose. supabase start needs Sudoless Docker: $SUDOLESS_DOCKER_CMD, then reboot" ;;
    *) note "docker: this Omarchy has no 'omarchy sudo docker' to say whether docker needs sudo" ;;
  esac
fi

printf "\n${W}%d passed, %d failed, %d warnings${R}\n" "$PASS" "$FAIL" "$WARN"
if (( FAIL > 0 )); then
  printf '\n%sFailed checks:%s\n' "$RED" "$R"
  printf '  ✗  %s\n' "${FAILURES[@]}"
  echo "Run ./rebuild.sh to install and link what is missing."
  exit 1
fi

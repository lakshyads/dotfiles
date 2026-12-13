#!/usr/bin/env bash
# platforms/omarchy/verify.sh: ./verify.sh on Omarchy.
#
# Usage (through ./verify.sh, which runs this on Linux):
#   ./verify.sh
#
# Reads ./compat-check.sh --tsv and fails on what this setup owns and finds
# wrong: a package row, agent, mise tool, npm global, skill or runtime pin that
# is missing, a link rebuild.sh makes that is missing or in conflict, and any
# command another copy conflicts with or shadows. Alternatives, web-or-mac
# rows and the settings links a later step will merge are shown, never failed.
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
owned=" ~/.dotfiles $(owned_links | cut -f1 | sed 's#^#~/#' | tr '\n' ' ') "
while IFS="$TAB" read -r _ key status detail; do
  if [[ "$owned" == *" $key "* ]]; then
    case "$status" in
      ok) pass "$key" ;;
      *) fail "$key: $status, $detail" ;;
    esac
  else
    case "$status" in
      ok|n/a) ;;
      *) note "$key: $status, $detail (merged over Omarchy's file by a later setup step)" ;;
    esac
  fi
done < <(check_rows Links)

printf "\n${W}%d passed, %d failed, %d warnings${R}\n" "$PASS" "$FAIL" "$WARN"
if (( FAIL > 0 )); then
  printf '\n%sFailed checks:%s\n' "$RED" "$R"
  printf '  ✗  %s\n' "${FAILURES[@]}"
  echo "Run ./rebuild.sh to install and link what is missing."
  exit 1
fi

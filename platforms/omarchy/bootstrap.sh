#!/usr/bin/env bash
# platforms/omarchy/bootstrap.sh: ./bootstrap.sh on Omarchy.
#
# Usage (through ./bootstrap.sh, which runs this on Linux):
#   ./bootstrap.sh           # asks for a Git identity if none is set
#   ./bootstrap.sh --full    # never asks; reports a missing identity instead
#
# In order: the compat-check gate; ~/.dotfiles; Git identity, only when
# missing; ./rebuild.sh; then the sign-ins only a person can do, and how
# docker is used: with sudo, Omarchy's default. Omarchy itself already
# provides what the Mac bootstrap installs by hand (a package manager, mise,
# Git), so nothing else is set up here. Safe to re-run.

set -uo pipefail

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=platforms/omarchy/lib.sh
source "$DOTFILES_DIR/platforms/omarchy/lib.sh"

FULL=false
case "${1:-}" in
  "") ;;
  --full) FULL=true ;;
  *) echo "usage: $0 [--full]" >&2; exit 64 ;;
esac

gate

section "Checkout"
ensure_dotfiles_link || exit 1
done_ "the ~/.dotfiles link points at this checkout"

section "Git identity"
for key in user.name user.email; do
  value="$(git config --global "$key" 2>/dev/null)"
  if [[ -n "$value" ]]; then
    done_ "$key is set"
  elif $FULL; then
    warn "$key is not set; run: git config --global $key \"…\""
  else
    read -r -p "  Git $key: " value
    if [[ -n "$value" ]]; then
      git config --global "$key" "$value" && done_ "$key set"
    else
      warn "$key left unset"
    fi
  fi
done

section "Rebuild"
rc=0
"$DOTFILES_DIR/platforms/omarchy/rebuild.sh" || rc=$?

section "Sign in"
cat <<'STEPS'
  These need you, once:
    claude                 then /login
    codex login
    opencode auth login
    cursor-agent login
    agy                    sign in when it asks
    gh auth login
    gcloud auth login
    sudo systemctl enable --now tailscaled
    sudo tailscale up
    stripe login
    supabase login
  Open Bitwarden, Postman and Infinitary from the app launcher and sign in there.
STEPS

# This setup keeps Omarchy's default, docker behind sudo. Only the person can
# give their account root-equivalent docker access, which supabase start
# needs, so this says how and changes nothing.
if docker_on_path; then
  access="$(docker_access)"
  [[ "$access" != unknown ]] && section "Docker"
  case "$access" in
    direct) done_ "docker runs without sudo (Sudoless Docker is on)" ;;
    after-reboot) warn "Sudoless Docker is on for your account; reboot to use docker without sudo" ;;
    sudo) cat <<STEPS
  docker runs with sudo, Omarchy's default, which this setup keeps:
  sudo docker, sudo docker compose. Omarchy keeps your account out of the
  docker group, which can act as root without a password.
  supabase start needs docker without sudo. Only if you need it, turn on
  Sudoless Docker; it asks your password and applies after a reboot:
    $SUDOLESS_DOCKER_CMD
STEPS
    ;;
  esac
fi

printf '\n  Then run ./verify.sh.\n'
exit "$rc"

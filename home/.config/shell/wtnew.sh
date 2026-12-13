# wtnew <branch> [base-branch] [target-path]: create a git worktree
# inside a bare-repo-pattern project (one with a .bare/ dir), as a
# sibling of .bare, and attach a herdr session to it if herdr is
# installed. Discovers the project root by walking up from $PWD, so
# it works from any project using this convention, not just one repo.
# base-branch defaults to the bare repo's origin/HEAD (per-project,
# e.g. set via `git --git-dir=.bare symbolic-ref refs/remotes/origin/HEAD
# refs/remotes/origin/develop`); target-path defaults to
# <project-root>/<branch>. If the target path is already a registered
# worktree of this repo, wtnew skips creation and just (re)attaches a
# herdr session to it - so the same command works for both making a
# new worktree and opening an existing one.
wtnew() {
  local branch="$1" base="$2" target="$3"
  if [[ -z "$branch" ]]; then
    echo "usage: wtnew <branch> [base-branch] [target-path]" >&2
    return 1
  fi

  local dir="$PWD" bare=""
  while [[ "$dir" != "/" ]]; do
    if [[ -d "$dir/.bare" ]]; then
      bare="$dir/.bare"
      break
    fi
    dir="$(dirname "$dir")"
  done

  if [[ -z "$bare" ]]; then
    echo "wtnew: no .bare directory found above $PWD" >&2
    return 1
  fi

  target="${target:-$dir/$branch}"
  if [[ -e "$target" ]]; then
    if git --git-dir="$bare" worktree list --porcelain | grep -qx "worktree $target"; then
      if command -v herdr >/dev/null 2>&1; then
        herdr worktree open --cwd "$dir" --path "$target" >/dev/null 2>&1
      fi
      return 0
    fi
    echo "wtnew: $target already exists" >&2
    return 1
  fi

  if [[ -z "$base" ]]; then
    base="$(git --git-dir="$bare" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')"
    base="${base:-main}"
  fi

  # A bare clone mirrors origin's refs/heads/* directly with no
  # remote-tracking refs populated (remote.origin.fetch unset), so
  # refs/remotes/origin/$branch can be missing or stale even when the
  # branch genuinely exists on origin. Deciding "does this branch
  # exist on origin" from that local mirror is unreliable - ask origin
  # directly with a targeted fetch of just that one ref first, and use
  # that as the source of truth for both the checkout path and the
  # tracking backfill below. $branch MUST stay braced (${branch})
  # here: zsh parses an unbraced "$branch:refs/..." as the :r history
  # modifier (strip suffix) rather than literal text, silently
  # mangling the refspec and making every fetch below fail.
  git --git-dir="$bare" config remote.origin.fetch "+refs/heads/*:refs/remotes/origin/*"
  local on_origin=1
  git --git-dir="$bare" fetch -q origin "refs/heads/${branch}:refs/remotes/origin/${branch}" 2>/dev/null || on_origin=0

  if git --git-dir="$bare" show-ref --verify --quiet "refs/heads/$branch"; then
    git --git-dir="$bare" worktree add "$target" "$branch" || return 1
    if [[ "$on_origin" == 1 ]] && ! git --git-dir="$bare" rev-parse --abbrev-ref --symbolic-full-name "$branch@{upstream}" >/dev/null 2>&1; then
      git --git-dir="$bare" branch --set-upstream-to="origin/$branch" "$branch"
    fi
  elif [[ "$on_origin" == 1 ]]; then
    # Local branch doesn't exist yet but origin does - create it
    # directly from the remote-tracking ref so git's default
    # branch.autoSetupMerge wires up tracking automatically.
    git --git-dir="$bare" worktree add "$target" -b "$branch" "origin/$branch" || return 1
  else
    git --git-dir="$bare" worktree add -b "$branch" "$target" "$base" || return 1
  fi

  if command -v herdr >/dev/null 2>&1; then
    # --cwd "$dir" scopes this to the repo's parent workspace explicitly;
    # without it, herdr infers scope from the calling pane and refuses
    # ("linked_worktree_source") when wtnew is run from inside another
    # worktree instead of the bare-repo root.
    herdr worktree open --cwd "$dir" --path "$target" >/dev/null 2>&1
  fi
}

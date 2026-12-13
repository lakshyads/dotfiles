---
tag:
  - type/cheatsheet
  - topic/omarchy
  - topic/package-management
related:
  - "[[homebrew-cheatsheet]]"
  - "[[asdf-cheatsheet]]"
  - "[[herdr-cheatsheet]]"
---

# Omarchy Cheat Sheet

How this repository runs on [Omarchy](https://omarchy.org) (Arch Linux with Hyprland), for example on the Linux side of a dual-boot Apple Silicon Mac. The same four commands work on both systems: on Linux each one hands over to `platforms/omarchy/<same name>`, and the Mac bodies are untouched. What gets installed is [`platforms/omarchy/packages.tsv`](../../platforms/omarchy/packages.tsv); the readiness report is [`docs/compat-check.md`](../compat-check.md).

---

## The four commands

```bash
cd ~/dotfiles                # wherever the checkout is
./compat-check.sh            # read-only report; every command below runs it first
./rebuild.sh --dry-run       # list every install and link; runs and writes nothing
./bootstrap.sh               # first run: ~/.dotfiles, Git identity if missing, rebuild, sign-in list
./rebuild.sh                 # install what is missing, link what is not linked; a second run does nothing
./update.sh                  # link the post-update hook, then `omarchy update`
./verify.sh                  # exit 1 on a missing install or link this setup owns, or a conflicting command
./verify.sh > ~/verify-report.txt 2>&1   # keep a report to share
```

Every command stops before changing anything unless `./compat-check.sh` exits 0, which it does only on a current Omarchy install. A legacy Omarchy Mac install, a package install with an old checkout still at `~/.local/share/omarchy`, or another Linux exits 2 and is left alone.

## Who installs what

| Treatment in `packages.tsv` | Installed by | Kept current by |
|---|---|---|
| `default` | Omarchy's base install (re-added by `omarchy pkg add` if removed) | `omarchy update` |
| `add-pacman` | one `omarchy pkg add <every missing package>` (one password prompt); a name missing from the local package index is left out with a warning, since one unknown name would stop the whole install | `omarchy update` |
| `add-agent` | `omarchy install ai cli <command>` (adds the account switcher, Herdr hooks and agent rules) | `omarchy update` |
| `add-aur` | `omarchy pkg aur add <package>` | `omarchy update` (AUR step) |
| `add-mise` | `mise install`, from [`platforms/omarchy/mise.toml`](../../platforms/omarchy/mise.toml), linked as `~/.config/mise/conf.d/dotfiles.toml` | `omarchy update` (`mise up`) |
| `add-recipe` | `platforms/omarchy/infinitary-alpha.sh install` | the post-update hook |
| `add-npm` | `./npm-globals.sh` (Node from mise) | the post-update hook |
| `alternative` | nothing: Omarchy ships another tool for the job | Omarchy |
| `skip`, `web-or-mac` | nothing | - |

Runtime pins: `~/.tool-versions` links to `home/.tool-versions` and `rebuild.sh` runs `mise install` from the home folder, so mise installs the same versions asdf does on the Mac. mise reads asdf's names (`nodejs`, `golang`).

`rebuild.sh` also runs `omarchy default editor nvim` and links `~/.dotfiles`, the repo's own skills (into `~/.agents/skills`, `~/.claude/skills` and `~/.gemini/config/skills`), the Claude Code status line script and the hook. A file or folder already in the way is moved to `<name>.backup-<date>-<time>`, never deleted. Omarchy's own skill links stay.

## Updates

`omarchy update` (also the menu's Update) runs every file in `~/.config/omarchy/hooks/post-update.d/` near its end. This repository's hook, [`platforms/omarchy/post-update.sh`](../../platforms/omarchy/post-update.sh), runs:

```bash
./npm-globals.sh update      # unpinned npm globals to latest; pins stay
./agent-skills.sh update     # npx skills update -g, then any missing skill
platforms/omarchy/infinitary-alpha.sh update   # newer alpha recipe, checked, then makepkg -si
```

A failing hook only prints `Hook failed: …`; the rest of the update still runs. The hook never pulls this checkout and never changes a pin: run `git pull` and `./rebuild.sh` yourself for that.

## Omarchy commands used here

```bash
omarchy pkg add <pkg...>          # install Arch packages that are missing (sudo)
omarchy pkg aur add <pkg...>      # same, from the AUR through yay
omarchy install ai cli <agent>    # claude, codex, opencode, cursor-agent, agy, …
omarchy install ai cli --check <agent>   # exit 0 when installed
omarchy default editor nvim       # the editor Omarchy's launchers open
omarchy update                    # packages, AUR, mise tools, migrations, then hooks
omarchy hook install post-update <file>  # Omarchy's own way to add a hook (rebuild.sh links instead)
```

## Infinitary alpha by hand

What `infinitary-alpha.sh` does, step by step, when you want to see it:

```bash
curl -fsSL https://downloads.getinfinitary.com/feeds/infinitary-builds.json |
  jq '.channels.alpha | {version, recipe: .systems.linux.arm64.arch}'
# then, with that url and sha256:
cd "$(mktemp -d)" && curl -fL -o PKGBUILD <url> &&
  printf '%s  %s\n' <sha256> PKGBUILD | sha256sum -c && makepkg -si
```

The script refuses a recipe whose SHA-256 does not match, or whose address is outside the release's own download folder. It records the installed recipe's checksum in `~/.local/state/dotfiles/infinitary-alpha.sha256`, so the hook rebuilds only when a new alpha is published.

## Gotchas

- **Pi**: Omarchy ships Pi as a package, so `npm-globals.sh` skips its npm entry on Linux; an npm copy would shadow it.
- **WezTerm**: not installed on Omarchy; Omarchy's default terminal runs Herdr. Its config link is Mac-only.
- **Settings files** (`~/.config/nvim`, Ghostty, Herdr, Claude Code's `settings.json`, Git): `verify.sh` lists them but does not fail on them yet; they need merging over Omarchy's own files rather than a plain link, which a later setup step adds.
- **Java and Python pins**: whether mise names the Java vendor build the same way and has a Python build for ARM Linux shows only on a real install; `./verify.sh` reports a pin mise could not install as missing.
- **Tests**: `tests/omarchy-setup.test.sh` runs the four commands against a throwaway Omarchy machine with stand-ins for every outside command. It proves the calls and file changes, not what Omarchy's commands do on a real boot.

# Omarchy's default settings files, for the tests

Copied unchanged from Omarchy 4.6.1 (github.com/basecamp/omarchy, tag v4.6.1),
which installs them into a new user's home:

| File here | Omarchy source | Installed as |
|---|---|---|
| `ghostty/config` | `config/ghostty/config` | `~/.config/ghostty/config` |
| `herdr/config.toml` | `config/herdr/config.toml` | `~/.config/herdr/config.toml` |
| `git/config` | `config/git/config` | `~/.config/git/config` |
| `bashrc` | `default/bashrc` | `~/.bashrc` |

`claude-settings.json` is not a copy. Its `theme` is what Omarchy's
`omarchy-theme-set-claude --activate` writes; its two hook entries stand in for
the ones `herdr integration install claude` adds, whose exact commands come
from Herdr, not Omarchy.

`tests/omarchy-setup.test.sh` seeds a fixture home with these and checks how
`./rebuild.sh` merges the personal settings over them. When Omarchy changes
one of these files, copy the new version here.

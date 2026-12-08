# deb2local

Install a `.deb` app into your home directory — no root, no package manager. You get a launcher in `~/.local/bin`, an app menu entry with the right icon, and full desktop integration. The deb itself is never modified or re-uploaded: you download it from the vendor's site and install it on your own machine.

Made for apps that ship as one self-contained directory (`/opt`-style, most Electron apps like VS Code, Slack, Discord, Foxglove Studio). Not for packages that spread files across the system and need dependency resolution — use Nix, Homebrew or apt for those.

## Usage

```bash
D2L=https://raw.githubusercontent.com/vadxx/deb2local/main/deb2local.sh

# any deb you downloaded from a vendor's site, e.g.:
curl -fsSL $D2L | bash -s -- ~/Downloads/foxglove-studio-latest-linux-amd64.deb   # https://foxglove.dev/download
curl -fsSL $D2L | bash -s -- ~/Downloads/code_*_amd64.deb                         # https://code.visualstudio.com/download
```

or clone the repo and run `./deb2local.sh /path/to/app.deb` directly.

The app name is taken from the deb's control file; override it with an optional second argument. Optional environment variables:

| Variable | Default | Purpose |
|---|---|---|
| `DEB2LOCAL_EXTRA_ARGS` | — | extra arguments for the launcher, e.g. Wayland tweaks |
| `DEB2LOCAL_WM_CLASS` | app name | `StartupWMClass` for window/icon grouping |
| `DEB2LOCAL_DISPLAY_NAME` | name from the vendor's `.desktop` | name shown in the app menu |

For Electron apps it sets up the SUID `chrome-sandbox` when sudo is available, otherwise it launches with `--no-sandbox`.

## Requirements

`ar`, `tar`, and `xz` (plus `zstd` if the deb uses `data.tar.zst`). Desktop integration uses `update-desktop-database` and `gtk-update-icon-cache` when present.

deb2local is an unofficial tool. All product names and trademarks belong to their respective owners; no affiliation or endorsement is implied.

## License

MIT

# dlssg-sm86-proton

A lightweight Steam/Proton wrapper toolkit to enable DLSS Frame Generation on Ampere (SM86) and Turing (SM75) GPUs by combining [dniminenn/dlssg-open](https://github.com/dniminenn/dlssg-open) (`v0.1.0`) and [sdli1995/dlssg_for_sm86](https://github.com/sdli1995/dlssg_for_sm86) (`0.4.3-bugfix2`).

## Requirements

- `curl`, `python3`, `tar`, `unzip`
- Optional: `fzf` (for interactive game selection in `dlssg-manage`)

## Install / Uninstall

```sh
./setup.sh install
./setup.sh upgrade                    # re-fetch pinned DLLs (keeps dlssg_sm86.ini)
./setup.sh uninstall [--keep-config]  # unlinks tracked games, then removes files
```

Installs `dlssg` and `dlssg-manage` to `~/.local/bin` (or `$XDG_BIN_HOME`) and downloads pinned upstream releases into `${XDG_DATA_HOME:-$HOME/.local/share}/dlssg-sm86-proton` without overwriting existing files (including `dlssg_sm86.ini`).

## Usage

### 1. Manage game files

```sh
dlssg-manage                                       # interactive link (includes manual path)
dlssg-manage link [--copy-ini] [--all] [-y] <path> # link directly (--all lists non-DLSSG games)
dlssg-manage unlink [--all] [-y] [path]            # unlink (shows tracked games first)
dlssg-manage status [--prune]                      # show tracked games (alias: list)
dlssg-manage prune                                 # remove missing entries from tracking
dlssg-manage doctor                                # verify setup, PATH, GPU, backups, and links
dlssg-manage edit                                  # edit default dlssg_sm86.ini in $EDITOR
```

### 2. Steam launch options

```text
dlssg %command%
```

When launched, `dlssg` auto-detects Turing (`7.5`) vs Ampere (`8.6`) via `nvidia-smi` (warns on unsupported GPUs; existing `NVCUDA_LITE_CC` / `DXVK_NVAPI_CUBIN_RETARGET_SM` take precedence), appends `dbghelp=n,b` to `WINEDLLOVERRIDES`, and temporarily swaps `nvcuda.dll` / `nvapi64.dll` in Proton and the prefix under a per-Proton lock, restoring originals on exit.

### Non-Steam use

`dlssg` needs `STEAM_COMPAT_DATA_PATH` and a `*/proton` argument:

```sh
STEAM_COMPAT_DATA_PATH=/path/to/prefix \
  dlssg /path/to/proton run /path/to/game.exe
```

### Crash recovery

If a hard crash interrupts `dlssg`, restore Proton's original DLLs with:

```sh
dlssg --restore /path/to/proton-dir [/path/to/prefix]
```

## License & Credits

The wrapper scripts in this repository are licensed under the [MIT License](LICENSE). No third-party binaries are bundled.

- **[dniminenn/dlssg-open](https://github.com/dniminenn/dlssg-open)** (MIT) — `nvcuda.dll`, `nvapi64.dll`
- **[sdli1995/dlssg_for_sm86](https://github.com/sdli1995/dlssg_for_sm86)** — `dbghelp.dll`, `dlssg_sm86.ini`, `dlssg_sm86/`

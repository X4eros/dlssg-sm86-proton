#!/bin/sh
set -eu

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BIN_DIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/dlssg-sm86-proton"

DLSSG_OPEN_REPO="dniminenn/dlssg-open"
DLSSG_OPEN_TAG="${DLSSG_OPEN_TAG:-v0.1.0}"
DLSSG_SM86_REPO="sdli1995/dlssg_for_sm86"
DLSSG_SM86_TAG="${DLSSG_SM86_TAG:-0.4.3-bugfix2}"

usage() {
    echo "Usage: $0 {install|upgrade|uninstall [--keep-config]}" >&2
    exit "${1:-1}"
}

fetch_release_asset() {
    repo="$1"
    tag="$2"
    python3 - "$repo" "$tag" <<'PY'
import json, sys, urllib.error, urllib.request
repo, tag = sys.argv[1], sys.argv[2]
url = f"https://api.github.com/repos/{repo}/releases/tags/{tag}"
req = urllib.request.Request(url, headers={"User-Agent": "dlssg-sm86-proton-setup"})
try:
    with urllib.request.urlopen(req, timeout=30) as resp:
        data = json.load(resp)
except urllib.error.HTTPError as exc:
    if exc.code == 403:
        print(f"error: GitHub API rate limit exceeded fetching {repo}@{tag} (HTTP 403)", file=sys.stderr)
    elif exc.code == 404:
        print(f"error: release {tag} not found in {repo} (HTTP 404)", file=sys.stderr)
    else:
        print(f"error: GitHub API error fetching {repo}@{tag}: HTTP {exc.code}", file=sys.stderr)
    sys.exit(1)
except urllib.error.URLError as exc:
    print(f"error: network error fetching {repo}@{tag}: {exc.reason}", file=sys.stderr)
    sys.exit(1)
assets = data.get("assets", [])
for a in assets:
    name = a.get("name", "").lower()
    if name.endswith((".tar.gz", ".tgz", ".tar.xz", ".zip")):
        digest = a.get("digest") or ""
        print(f"{a['browser_download_url']}\t{digest}")
        sys.exit(0)
print(f"error: no archive asset found in release {tag} of {repo}", file=sys.stderr)
sys.exit(1)
PY
}

verify_sha256() {
    file="$1"
    expected_digest="$2"
    case "$expected_digest" in
        sha256:*)
            expected="${expected_digest#sha256:}"
            if command -v sha256sum >/dev/null 2>&1; then
                actual=$(sha256sum "$file" | awk '{print $1}')
                if [ "$actual" != "$expected" ]; then
                    echo "error: SHA-256 mismatch for $(basename -- "$file")" >&2
                    echo "  expected: $expected" >&2
                    echo "  actual:   $actual" >&2
                    exit 1
                fi
                echo "Verified SHA-256 for $(basename -- "$file")"
            fi
            ;;
    esac
}

download_and_extract() {
    url="$1"
    dest="$2"
    digest="${3:-}"
    fname=$(basename -- "$url")
    archive="$dest/$fname"
    mkdir -p "$dest"
    echo "Downloading $url ..."
    curl -fsSL -o "$archive" "$url"
    if [ -n "$digest" ]; then
        verify_sha256 "$archive" "$digest"
    fi
    case "$fname" in
        *.tar.gz|*.tgz) tar -xzf "$archive" -C "$dest" ;;
        *.tar.xz)       tar -xJf "$archive" -C "$dest" ;;
        *.zip)          unzip -q "$archive" -d "$dest" ;;
        *)
            echo "error: unsupported archive format: $fname" >&2
            exit 1
            ;;
    esac
}

case "${1:-}" in
    install|upgrade|--update)
        UPGRADE=0
        if [ "$1" = "upgrade" ] || [ "$1" = "--update" ]; then
            UPGRADE=1
        fi
        for cmd in curl python3 tar unzip; do
            if ! command -v "$cmd" >/dev/null 2>&1; then
                echo "error: required command not found: $cmd" >&2
                exit 1
            fi
        done

        TMPDIR=$(mktemp -d)
        trap 'rm -rf "$TMPDIR"' EXIT INT TERM

        mkdir -p "$BIN_DIR" "$DATA_DIR"

        NEED_OPEN=0
        if [ "$UPGRADE" -eq 1 ] || [ ! -f "$DATA_DIR/nvcuda.dll" ] || [ ! -f "$DATA_DIR/nvapi64.dll" ]; then
            NEED_OPEN=1
        fi

        if [ "$NEED_OPEN" -eq 1 ]; then
            OPEN_INFO=$(fetch_release_asset "$DLSSG_OPEN_REPO" "$DLSSG_OPEN_TAG")
            OPEN_URL=$(printf '%s\n' "$OPEN_INFO" | cut -f1)
            OPEN_DIGEST=$(printf '%s\n' "$OPEN_INFO" | cut -f2)
            download_and_extract "$OPEN_URL" "$TMPDIR/dlssg-open" "$OPEN_DIGEST"

            NVCUDA_PATH=$(find "$TMPDIR/dlssg-open" -type f -name "nvcuda.dll" | head -n 1)
            NVAPI_PATH=$(find "$TMPDIR/dlssg-open" -type f -name "nvapi64.dll" | head -n 1)
            if [ -z "$NVCUDA_PATH" ] || [ -z "$NVAPI_PATH" ]; then
                echo "error: nvcuda.dll or nvapi64.dll not found in dlssg-open release" >&2
                exit 1
            fi
            if [ "$UPGRADE" -eq 1 ] || [ ! -f "$DATA_DIR/nvcuda.dll" ]; then
                cp "$NVCUDA_PATH" "$DATA_DIR/nvcuda.dll"
            fi
            if [ "$UPGRADE" -eq 1 ] || [ ! -f "$DATA_DIR/nvapi64.dll" ]; then
                cp "$NVAPI_PATH" "$DATA_DIR/nvapi64.dll"
            fi
        else
            echo "Skipping dlssg-open download (already present in $DATA_DIR)"
        fi

        NEED_SM86=0
        if [ "$UPGRADE" -eq 1 ] || [ ! -f "$DATA_DIR/dbghelp.dll" ] || [ ! -f "$DATA_DIR/dlssg_sm86.ini" ] || [ ! -d "$DATA_DIR/dlssg_sm86" ]; then
            NEED_SM86=1
        fi

        if [ "$NEED_SM86" -eq 1 ]; then
            SM86_INFO=$(fetch_release_asset "$DLSSG_SM86_REPO" "$DLSSG_SM86_TAG")
            SM86_URL=$(printf '%s\n' "$SM86_INFO" | cut -f1)
            SM86_DIGEST=$(printf '%s\n' "$SM86_INFO" | cut -f2)
            download_and_extract "$SM86_URL" "$TMPDIR/dlssg-sm86" "$SM86_DIGEST"

            DBGHELP_PATH=$(find "$TMPDIR/dlssg-sm86" -type f -path "*/alternatives/dbghelp.dll" | head -n 1)
            INI_PATH=$(find "$TMPDIR/dlssg-sm86" -type f -name "dlssg_sm86.ini" | head -n 1)
            SM86_DIR_PATH=$(find "$TMPDIR/dlssg-sm86" -type d -name "dlssg_sm86" | head -n 1)

            if [ -z "$DBGHELP_PATH" ] || [ -z "$INI_PATH" ] || [ -z "$SM86_DIR_PATH" ]; then
                echo "error: expected files (alternatives/dbghelp.dll, dlssg_sm86.ini, dlssg_sm86/) not found in dlssg_for_sm86 release" >&2
                exit 1
            fi

            if [ "$UPGRADE" -eq 1 ] || [ ! -f "$DATA_DIR/dbghelp.dll" ]; then
                cp "$DBGHELP_PATH" "$DATA_DIR/dbghelp.dll"
            fi
            [ -f "$DATA_DIR/dlssg_sm86.ini" ] || cp "$INI_PATH" "$DATA_DIR/dlssg_sm86.ini"
            if [ "$UPGRADE" -eq 1 ] && [ -d "$DATA_DIR/dlssg_sm86" ]; then
                rm -rf "$DATA_DIR/dlssg_sm86"
            fi
            [ -d "$DATA_DIR/dlssg_sm86" ] || cp -r "$SM86_DIR_PATH" "$DATA_DIR/dlssg_sm86"
        else
            echo "Skipping dlssg_for_sm86 download (already present in $DATA_DIR)"
        fi

        cp "$HERE/dlssg" "$BIN_DIR/dlssg"
        cp "$HERE/dlssg-manage" "$BIN_DIR/dlssg-manage"
        chmod 0755 "$BIN_DIR/dlssg" "$BIN_DIR/dlssg-manage"

        echo "Installed (dlssg-open $DLSSG_OPEN_TAG, dlssg_for_sm86 $DLSSG_SM86_TAG):"
        echo "  $BIN_DIR/dlssg"
        echo "  $BIN_DIR/dlssg-manage"
        echo "  $DATA_DIR/nvcuda.dll"
        echo "  $DATA_DIR/nvapi64.dll"
        echo "  $DATA_DIR/dbghelp.dll"
        echo "  $DATA_DIR/dlssg_sm86.ini"
        echo "  $DATA_DIR/dlssg_sm86/"
        echo ""
        echo "Quick start:"
        echo "  1. Link files into a game:   dlssg-manage"
        echo "  2. Steam launch options:     dlssg %command%"
        echo "  3. Check your setup anytime: dlssg-manage doctor"
        ;;
    -h|--help)
        usage 0
        ;;
    uninstall)
        KEEP_CONFIG=0
        if [ "${2:-}" = "--keep-config" ]; then
            KEEP_CONFIG=1
        fi
        if [ -f "$DATA_DIR/linked.json" ] && [ -s "$DATA_DIR/linked.json" ]; then
            if [ -x "$BIN_DIR/dlssg-manage" ]; then
                "$BIN_DIR/dlssg-manage" unlink --all --yes || true
            elif [ -x "$HERE/dlssg-manage" ]; then
                "$HERE/dlssg-manage" unlink --all --yes || true
            fi
        fi
        rm -f "$BIN_DIR/dlssg" "$BIN_DIR/dlssg-manage"
        if [ "$KEEP_CONFIG" -eq 1 ]; then
            rm -f "$DATA_DIR/nvcuda.dll" "$DATA_DIR/nvapi64.dll" "$DATA_DIR/dbghelp.dll"
            rm -rf "$DATA_DIR/dlssg_sm86"
            echo "Removed binaries (kept config in $DATA_DIR):"
            echo "  $BIN_DIR/dlssg"
            echo "  $BIN_DIR/dlssg-manage"
        else
            rm -rf "$DATA_DIR"
            echo "Removed:"
            echo "  $BIN_DIR/dlssg"
            echo "  $BIN_DIR/dlssg-manage"
            echo "  $DATA_DIR"
        fi
        ;;
    *)
        usage
        ;;
esac

#!/bin/bash
# deb2local - install a self-contained .deb app (e.g. Electron, /opt-style) into ~/.local without root
set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Usage: $0 /path/to/app.deb [app-name]"
    echo "  app-name defaults to the Package field from the deb control file"
    echo "Optional env:"
    echo "  DEB2LOCAL_EXTRA_ARGS  extra args for the launcher, e.g. '--ozone-platform-hint=auto'"
    echo "  DEB2LOCAL_WM_CLASS    StartupWMClass for the desktop entry (default: app-name)"
    echo "  DEB2LOCAL_DISPLAY_NAME  display name in the app menu (default: app-name)"
    exit 1
fi

DEB_FILE="$1"
[ -f "$DEB_FILE" ] || { echo "Error: '$DEB_FILE' not found."; exit 1; }

decompress() {  # stream a deb archive member to stdout
    case "$1" in
        *.xz)  ar p "$DEB_FILE" "$1" | xz -dc ;;
        *.gz)  ar p "$DEB_FILE" "$1" | gzip -dc ;;
        *.zst) ar p "$DEB_FILE" "$1" | zstd -dc ;;
    esac
}

CTRL_MEMBER=$(ar t "$DEB_FILE" | grep -m1 '^control\.tar\.' || true)
APP_NAME="${2:-$( [ -n "$CTRL_MEMBER" ] && decompress "$CTRL_MEMBER" | tar -xO ./control | awk '/^Package:/{print $2; exit}' || true )}"
[ -n "$APP_NAME" ] || { echo "Error: could not detect package name."; exit 1; }

INSTALL_DIR="$HOME/.local/opt/$APP_NAME"
BIN_DIR="$HOME/.local/bin"
APPS_DIR="$HOME/.local/share/applications"
ICONS_DIR="$HOME/.local/share/icons/hicolor"

extract_member() {
    local member="$1" target_dir="$2"
    shift 2
    case "$member" in
        *.xz)  ar p "$DEB_FILE" "$member" | tar -xJ -C "$target_dir" "$@" ;;
        *.gz)  ar p "$DEB_FILE" "$member" | tar -xz -C "$target_dir" "$@" ;;
        *.zst) ar p "$DEB_FILE" "$member" | tar --zstd -x -C "$target_dir" "$@" ;;
        *)     echo "Error: unsupported archive format: $member"; exit 1 ;;
    esac
}

DATA_MEMBER=$(ar t "$DEB_FILE" | grep -m1 '^data\.tar\.' || true)
[ -n "$DATA_MEMBER" ] || { echo "Error: no data.tar.* in $DEB_FILE"; exit 1; }

rm -rf "$INSTALL_DIR" "$APPS_DIR/$APP_NAME.desktop"
mkdir -p "$INSTALL_DIR" "$BIN_DIR" "$APPS_DIR" "$ICONS_DIR"

# Extract the app payload (try /opt/<Name> first, fall back to full data archive)
if extract_member "$DATA_MEMBER" "$INSTALL_DIR" --strip-components=2 --wildcards './opt/*/*' 'opt/*/*' 2>/dev/null \
    && [ "$(find "$INSTALL_DIR" -mindepth 1 | head -n1)" ]; then
    :
else
    rm -rf "$INSTALL_DIR"; mkdir -p "$INSTALL_DIR"
    extract_member "$DATA_MEMBER" "$INSTALL_DIR"
fi

# Icons from /usr/share (leading './' counts as a tar path component)
extract_member "$DATA_MEMBER" "$HOME/.local/share" --strip-components=3 --wildcards './usr/share/icons/*' 'usr/share/icons/*' 2>/dev/null || true
extract_member "$DATA_MEMBER" "$HOME/.local/share" --strip-components=3 --wildcards './usr/share/pixmaps/*' 'usr/share/pixmaps/*' 2>/dev/null || true

NAME_HINT="${APP_NAME%%-*}"
BIN_PATH=$(find "$INSTALL_DIR" -maxdepth 5 -type f -executable -name "*${NAME_HINT}*" ! -name '*.so*' | head -n1)
[ -n "$BIN_PATH" ] || BIN_PATH=$(find "$INSTALL_DIR" -maxdepth 5 -type f -executable ! -name '*.so*' ! -name 'chrome-sandbox' ! -name '*crashpad*' | head -n1)
[ -n "$BIN_PATH" ] || { echo "Error: no executable found in $INSTALL_DIR"; exit 1; }

# Electron SUID sandbox: prefer root-owned if sudo is available, else fall back to --no-sandbox
EXTRA_ARGS="${DEB2LOCAL_EXTRA_ARGS:-}"
SANDBOX=$(find "$INSTALL_DIR" -maxdepth 5 -type f -name chrome-sandbox | head -n1)
if [ -n "$SANDBOX" ]; then
    if sudo -n true 2>/dev/null; then
        sudo chown root:root "$SANDBOX"
        sudo chmod 4755 "$SANDBOX"
    else
        EXTRA_ARGS="$EXTRA_ARGS --no-sandbox"
        echo "Note: no sudo; Electron app will run with --no-sandbox."
    fi
fi

cat << EOF > "$BIN_DIR/$APP_NAME"
#!/bin/bash
exec "$BIN_PATH" $EXTRA_ARGS "\$@"
EOF
chmod +x "$BIN_DIR/$APP_NAME"

# Default display name from the vendor .desktop (skip helper entries like URL handlers)
DESKTOP_TMP=$(mktemp -d)
extract_member "$DATA_MEMBER" "$DESKTOP_TMP" --strip-components=3 --wildcards './usr/share/applications/*.desktop' 'usr/share/applications/*.desktop' 2>/dev/null || true
VENDOR_NAME=""
for f in "$DESKTOP_TMP"/applications/*.desktop "$DESKTOP_TMP"/*.desktop; do
    [ -f "$f" ] || continue
    n=$(awk -F= '/^Name=/{print $2; exit}' "$f")
    [ -n "$n" ] && ! grep -qi 'url handler\|urlhandler' "$f" && { VENDOR_NAME="$n"; break; }
done
rm -rf "$DESKTOP_TMP"

ICON_PATH=$(find "$HOME/.local/share/icons" -path "*/apps/${APP_NAME}.png" | awk -F/ '{print $(NF-2)+0, $0}' | sort -rn | head -n1 | cut -d' ' -f2-)
[ -n "$ICON_PATH" ] || ICON_PATH=$(find "$HOME/.local/share/pixmaps" -name "*${APP_NAME}*.png" | head -n1)

cat << EOF > "$APPS_DIR/$APP_NAME.desktop"
[Desktop Entry]
Name=${DEB2LOCAL_DISPLAY_NAME:-${VENDOR_NAME:-$APP_NAME}}
Comment=Installed by deb2local
Exec=$BIN_DIR/$APP_NAME %U
Icon=${ICON_PATH:-$APP_NAME}
Terminal=false
Type=Application
Categories=Utility;
StartupWMClass=${DEB2LOCAL_WM_CLASS:-$APP_NAME}
EOF

update-desktop-database "$APPS_DIR" 2>/dev/null || true
gtk-update-icon-cache -f -t "$ICONS_DIR" 2>/dev/null || true

echo "Installed: $BIN_DIR/$APP_NAME"
echo "Desktop entry: $APPS_DIR/$APP_NAME.desktop"

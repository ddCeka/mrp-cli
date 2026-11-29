#!/usr/bin/env bash
set -e

if [[ -n "$1" ]]; then
    VERSION="${1#v}"
    mkdir -p config
    if [[ -f config/.info ]] && grep -q '^VERSION=' config/.info; then
        sed -i "s|^VERSION=.*|VERSION=\"$VERSION\"|" config/.info
    else
        printf 'VERSION="%s"\n' "$VERSION" >> config/.info
    fi
elif [[ -f config/.info ]]; then
    # shellcheck source=/dev/null
    source config/.info
    VERSION="${VERSION#v}"
fi

VERSION="${VERSION:-0.0.1}"
PKG_DIR="build"
PREFIX_PATH="$PKG_DIR/data/data/com.termux/files/usr"
MODULE_PATH="$PKG_DIR/data/data/com.termux/files/home/.config/mrp"

rm -rf "$PKG_DIR"
mkdir -p "$PKG_DIR/DEBIAN" "$PREFIX_PATH/bin" "$MODULE_PATH"
chmod 0755 "$PKG_DIR/DEBIAN"

cp mrp "$PREFIX_PATH/bin/mrp"
cp main.sh sources.json "$MODULE_PATH/"
cp -r config modules root "$MODULE_PATH/"

# Exclude runtime user files from the package archive
rm -rf "$MODULE_PATH/config/.config" "$MODULE_PATH/assets" "$MODULE_PATH/apps"

sed -i '1s|^#!/usr/bin/env bash|#!/data/data/com.termux/files/usr/bin/env bash|' "$PREFIX_PATH/bin/mrp"
chmod 755 "$PREFIX_PATH/bin/mrp"

INSTALLED_SIZE=$(du -sk "$PKG_DIR/data" | cut -f1)

command cat > "$PKG_DIR/DEBIAN/control" <<EOF
Package: mrp-cli
Version: $VERSION
Architecture: all
Maintainer: ddCeka
Installed-Size: $INSTALLED_SIZE
Depends: aapt2, openjdk-21, apkeditor, curl, wget, ncurses-utils, dialog, pup, jq, unzip
Description: A TUI Wrapper for Morphe CLI
EOF

dpkg-deb --build --root-owner-group "$PKG_DIR" "mrp-cli_${VERSION}_all-termux.deb"
rm -rf "$PKG_DIR"

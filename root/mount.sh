#!/system/bin/sh

SRC_DIR="$1"
PKG_NAME="$2"
APP_NAME="$3"
APP_VER="$4"
SOURCE="$5"

if [ -z "$SRC_DIR" ] || [ -z "$PKG_NAME" ] || [ -z "$APP_NAME" ] || [ -z "$APP_VER" ] || [ -z "$SOURCE" ]; then
    exit 1
fi

LOG_FILE="/storage/emulated/0/AppManager/apks/logs/mount_log.txt"
mkdir -p "/storage/emulated/0/AppManager/apks/logs"
rm -f "$LOG_FILE"

log() {
    printf -- '- %s\n' "$1" >> "$LOG_FILE"
}

log "START"

for DIR in /data/local/tmp/mrp /data/adb/post-fs-data.d /data/adb/service.d; do
    if [ ! -d "$DIR" ]; then
        mkdir -p "$DIR"
        log "$DIR created."
    fi
done

for FILE in \
    "/data/adb/post-fs-data.d/umount_${PKG_NAME}.sh" \
    "/data/adb/service.d/mount_${PKG_NAME}.sh" \
    "/data/local/tmp/mrp/${PKG_NAME}.apk"; do
    if [ -e "$FILE" ]; then
        rm -f "$FILE"
        log "$FILE deleted."
    fi
done

log "Checking if $APP_NAME $APP_VER is installed"
INSTALLED_VER=$(dumpsys package "$PKG_NAME" 2>/dev/null | sed -n '/versionName/s/.*=//p' | head -n 1 | tr -d '\r')

if ! pm list packages | grep -q "^package:${PKG_NAME}$" || [ "$INSTALLED_VER" != "$APP_VER" ]; then
    log "$APP_NAME $APP_VER is NOT installed (found: ${INSTALLED_VER:-none}) !!"
    log "Installing $APP_NAME $APP_VER..."

    if [ -d "$SRC_DIR/apps/$APP_NAME/$APP_VER" ]; then
        pm install --user 0 -r "$SRC_DIR/apps/$APP_NAME/$APP_VER/"*.apk >> "$LOG_FILE" 2>&1
        log "$APP_NAME $APP_VER [split] installed."
    else
        pm install --user 0 -r "$SRC_DIR/apps/$APP_NAME/$APP_VER.apk" >> "$LOG_FILE" 2>&1
        log "$APP_NAME $APP_VER installed."
    fi
fi

if ! pm list packages | grep -q "^package:${PKG_NAME}$"; then
    log "$APP_NAME $APP_VER installation failed !!"
    log "Exit !!"
    exit 1
fi

STOCK_APP_PATH=$(pm path "$PKG_NAME" | sed -n '/base\.apk/s/package://p' | head -n 1 | tr -d '\r')
PATCHED_APP_PATH="/data/local/tmp/mrp/${PKG_NAME}.apk"

if [ -z "$STOCK_APP_PATH" ]; then
    log "Could not resolve STOCK_APP_PATH for $PKG_NAME !!"
    exit 1
fi

log "Force stopping..."
am force-stop "$PKG_NAME"

log "Unmounting previous mounts..."
grep "$PKG_NAME" /proc/mounts | cut -d " " -f 2 | sed 's/apk.*/apk/' | xargs -r umount -l

log "Copying apk to $PATCHED_APP_PATH..."
cp -f "$SRC_DIR/apps/$APP_NAME/$APP_VER-$SOURCE.apk" "$PATCHED_APP_PATH"
if [ ! -f "$PATCHED_APP_PATH" ]; then
    log "Path: $PATCHED_APP_PATH does not exist !!"
    log "Exit !!"
    exit 1
fi

log "Setting up permissions..."
chmod 644 "$PATCHED_APP_PATH"
chown system:system "$PATCHED_APP_PATH"
chcon u:object_r:apk_data_file:s0 "$PATCHED_APP_PATH"

log "Mounting app..."
mount -o bind "$PATCHED_APP_PATH" "$STOCK_APP_PATH"

if ! grep -q "$PKG_NAME" /proc/mounts; then
    log "Mount failed !!"
    log "Exit !!"
    exit 1
fi

log "Force stopping & clearing cache..."
am force-stop "$PKG_NAME"
pm clear --cache-only "$PKG_NAME"

log "Creating boot scripts..."
cat << EOF > "/data/adb/service.d/mount_${PKG_NAME}.sh"
#!/system/bin/sh
while [ "\$(getprop sys.boot_completed | tr -d '\r')" != "1" ]; do sleep 5; done

BASE_PATH="$PATCHED_APP_PATH"
STOCK_PATH="\$(pm path "$PKG_NAME" | sed -n '/base\.apk/s/package://p' | head -n 1 | tr -d '\r')"
am force-stop "$PKG_NAME"
chcon u:object_r:apk_data_file:s0 "\$BASE_PATH"
[ -n "\$STOCK_PATH" ] && mount -o bind "\$BASE_PATH" "\$STOCK_PATH"
am force-stop "$PKG_NAME"
EOF

cat << EOF > "/data/adb/post-fs-data.d/umount_${PKG_NAME}.sh"
#!/system/bin/sh
STOCK_PATH="\$(pm path "$PKG_NAME" | sed -n '/base\.apk/s/package://p' | head -n 1 | tr -d '\r')"
[ -n "\$STOCK_PATH" ] && umount -l "\$STOCK_PATH"
grep "$PKG_NAME" /proc/mounts | cut -d " " -f 2 | sed 's/apk.*/apk/' | xargs -r umount -l
EOF

chmod 0755 "/data/adb/service.d/mount_${PKG_NAME}.sh"
chmod 0755 "/data/adb/post-fs-data.d/umount_${PKG_NAME}.sh"

log "Install Successful."
log "End."
exit 0

#!/usr/bin/env bash

getInstalledVersion() {
    [[ "$PKG_NAME" =~ ^[a-zA-Z0-9._]+$ ]] || return 1
    if [[ "$ROOT_ACCESS" == true ]] && su -c "pm list packages | grep -q '^package:${PKG_NAME}$'"; then
        INSTALLED_VERSION=$(su -c "dumpsys package '$PKG_NAME'" | sed -n '/versionName/s/.*=//p' | head -n 1)
    fi
}

mountApp() {
    notify info "Please Wait !!\nMounting $APP_NAME..."
    if su -mm -c "/system/bin/sh '$SRC/root/mount.sh' '$SRC' '$PKG_NAME' '$APP_NAME' '$APP_VER' '$SOURCE'" &> /dev/null; then
        notify msg "$APP_NAME Mounted Successfully !!"
    else
        notify msg "Mount Installation Failed !!\nOpening mount log..."
        termux-open --send "$STORAGE/logs/mount_log.txt" &> /dev/null
        return 1
    fi

    if [[ "$LAUNCH_APP_AFTER_MOUNT" == "on" ]]; then
        tput cnorm
        su -c "
            IME_PKG=\$(settings get secure default_input_method | cut -d/ -f1)
            [ -n \"\$IME_PKG\" ] && pidof \"\$IME_PKG\" | xargs -r kill -9
            ACTIVITY=\$(pm resolve-activity --brief '$PKG_NAME' | tail -n 1)
            [ -n \"\$ACTIVITY\" ] && am start -n \"\$ACTIVITY\"
            pidof com.termux | xargs -r kill -9
        " &> /dev/null
    fi
}

unmountApp() {
    local SELECTED_PKG MOUNTED_PKGS=()

    readarray -t MOUNTED_PKGS < <(
        su -c 'for f in /data/local/tmp/mrp/*.apk; do [ -e "$f" ] && basename "$f" .apk; done' 2> /dev/null
    )

    if (( ${#MOUNTED_PKGS[@]} == 0 )); then
        notify msg "No mounted app present!!"
        return 0
    fi

    SELECTED_PKG=$(
        "${DIALOG[@]}" \
            --title '| Unmount App |' \
            --no-items \
            --ok-label 'Select' \
            --cancel-label 'Back' \
            --menu "$NAVIGATION_HINT" -1 -1 0 \
            "${MOUNTED_PKGS[@]}" \
            2>&1 > /dev/tty
    ) || return 0

    [[ "$SELECTED_PKG" =~ ^[a-zA-Z0-9._]+$ ]] || return 1

    if su -mm -c "/system/bin/sh '$SRC/root/unmount.sh' '$SELECTED_PKG'" &> /dev/null; then
        notify msg "Unmount Successful !!"
    else
        notify msg "Unmount Failed !!"
    fi
}

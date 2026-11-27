#!/usr/bin/env bash

installApp() {
    local CANONICAL_VER

    if [[ "$ROOT_ACCESS" == true ]]; then
        mountApp
    else
        notify info "Moving patched $APP_NAME apk to Internal Storage..."
        CANONICAL_VER=${APP_VER//:/}
        mkdir -p "$STORAGE/patched"
        if mv "apps/$APP_NAME/$APP_VER-$SOURCE.apk" "$STORAGE/patched/$APP_NAME-$CANONICAL_VER-$SOURCE.apk" &> /dev/null; then
            notify msg "Saved to:\n$STORAGE/patched/$APP_NAME-$CANONICAL_VER-$SOURCE.apk"
        else
            notify msg "Failed to move patched APK to storage."
        fi
    fi

    unset PKG_NAME APP_NAME APKMIRROR_APP_NAME APP_VER
}

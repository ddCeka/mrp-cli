#!/usr/bin/env bash

antisplitApp() {
    local APP_DIR="apps/$APP_NAME/$APP_VER"
    local BUNDLE_FILE="apps/$APP_NAME/$APP_VER.apkm"
    local MERGED_APK="apps/$APP_NAME/$APP_VER.apk"
    local RAW_LOCALE LOCALE MERGED_SIZE

    notify info "Please Wait !!\nMerging split APKs..."

    if [[ ! -d "$APP_DIR" ]]; then
        if [[ ! -f "$BUNDLE_FILE" ]]; then
            notify msg "Split APK bundle not found:\n$BUNDLE_FILE"
            return 1
        fi

        RAW_LOCALE=$(getprop persist.sys.locale)
        [[ -z "$RAW_LOCALE" ]] && RAW_LOCALE=$(getprop ro.product.locale)
        LOCALE="${RAW_LOCALE%%-*}"
        [[ -z "$LOCALE" ]] && LOCALE="en"

        mkdir -p "$APP_DIR"
        unzip -qqo \
            "$BUNDLE_FILE" \
            "base.apk" \
            "split_config.${ARCH//-/_}.apk" \
            "split_config.${LOCALE}.apk" \
            "split_config."*dpi.apk \
            -d "$APP_DIR" 2>/dev/null

        if [[ ! -f "$APP_DIR/base.apk" ]]; then
            rm -rf "$APP_DIR"
            notify msg "Failed to extract base.apk from bundle.\nThe APKM file may be corrupted."
            return 1
        fi
    fi

    if ! apkeditor m -i "$APP_DIR" -o "$MERGED_APK" &> /dev/null || [[ ! -s "$MERGED_APK" ]]; then
        rm -rf "$APP_DIR" "$MERGED_APK"
        notify msg "Unable to merge split APKs!!\nApkEditor failed or is not working properly."
        return 1
    fi

    rm -rf "$APP_DIR"

    if [[ "$ROOT_ACCESS" != true ]]; then
        rm -f "$BUNDLE_FILE"
    fi

    MERGED_SIZE=$(stat -c %s "$MERGED_APK" 2>/dev/null || echo 0)
    setEnv "APP_SIZE" "$MERGED_SIZE" update "apps/$APP_NAME/.data"
}

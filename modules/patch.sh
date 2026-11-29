#!/usr/bin/env bash

findPatchedApp() {
    if [[ -e "apps/$APP_NAME/$APP_VER-$SOURCE.apk" ]]; then
        "${DIALOG[@]}" \
            --title '| Patched apk found |' \
            --defaultno \
            --yes-label 'Patch' \
            --no-label 'Install' \
            --help-button \
            --help-label 'Back' \
            --yesno "Current directory already contains Patched $APP_NAME version $APP_VER.\n\n\nDo you want to patch $APP_NAME again?" -1 -1
        case "$?" in
            0)
                rm -f "apps/$APP_NAME/$APP_VER-$SOURCE.apk"
                ;;
            1)
                TASK="INSTALL_APP"
                return 1
                ;;
            *)
                return 1
                ;;
        esac
    fi
    return 0
}

patchApp() {
    local ARGUMENTS=() EXIT_CODE

    if [[ ! -e "apps/$APP_NAME/$APP_VER.apk" ]]; then
        notify msg "Apk not found !!\nTry importing Apk from Storage."
        return 1
    fi

    readarray -t ARGUMENTS < <(
        jq -nrc --arg PKG_NAME "$PKG_NAME" --argjson ENABLED_PATCHES "$ENABLED_PATCHES" '
            $ENABLED_PATCHES[] |
            select(.pkgName == $PKG_NAME) |
            .options as $OPTIONS |
            .patches[] |
            . as $PATCH_NAME |
            "-e",
            $PATCH_NAME,
            (
                $OPTIONS[] |
                if .patchName == $PATCH_NAME and .value != null then
                    "-O" + .key + "=" + (
                        if (.value | type) == "array" then
                            "[" + (.value | join(",")) + "]"
                        else
                            (.value | tostring)
                        end
                    )
                else
                    empty
                end
            )
        '
    )

    mkdir -p "$STORAGE/logs"
    [[ -f "$STORAGE/morphe.keystore" ]] && ARGUMENTS+=(--keystore="$STORAGE/morphe.keystore")

    if [[ "$PREFER_STRIP_LIB" == "on" && -n "$ARCH" ]]; then
        local APK_ABIS
        APK_ABIS=$(unzip -Z1 "apps/$APP_NAME/$APP_VER.apk" "lib/*" 2>/dev/null | cut -d'/' -f2 | sort -u)
        if grep -Fxq "$ARCH" <<< "$APK_ABIS" && (( $(wc -l <<< "$APK_ABIS") > 1 )); then
            ARGUMENTS+=(--striplibs="$ARCH")
        fi
    fi

    {
        printf 'Root Access: %s\nApp: %s v%s\nArchitecture: %s\nCLI: %s\nPatches: %s\nArguments: %s\n\nLogs:\n' \
            "$ROOT_ACCESS" "$APP_NAME" "$APP_VER" "$ARCH" "$CLI_FILE" "$PATCHES_FILE" "${ARGUMENTS[*]}"
    } > "$STORAGE/logs/patch_log.txt"

    java -jar "$CLI_FILE" patch \
        --continue-on-error --force --exclusive -p "$PATCHES_FILE" \
        --out="apps/$APP_NAME/$APP_VER-$SOURCE.apk" \
        "${ARGUMENTS[@]}" \
        "apps/$APP_NAME/$APP_VER.apk" 2>&1 |
        tee -a "$STORAGE/logs/patch_log.txt" |
        "${DIALOG[@]}" \
            --ok-label 'Continue' \
            --cursor-off-label \
            --programbox "Patching $APP_NAME $APP_VER" -1 -1

    EXIT_CODE=${PIPESTATUS[0]}
    tput civis

    if [[ $EXIT_CODE -ne 0 ]] || [[ ! -f "apps/$APP_NAME/$APP_VER-$SOURCE.apk" ]]; then
        rm -rf "assets/morphe-data"
        notify msg "Patching failed (exit code: $EXIT_CODE) !!\nCheck $STORAGE/logs/patch_log.txt"
        return 1
    fi
    if [[ ! -f "$STORAGE/morphe.keystore" && -f "assets/morphe-data/morphe.keystore" ]]; then
        cp "assets/morphe-data/morphe.keystore" "$STORAGE/morphe.keystore"
    fi
    rm -rf "assets/morphe-data"
}

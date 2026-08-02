#!/usr/bin/bash

findPatchedApp() {
    if [ -e "apps/$APP_NAME/$APP_VER-$SOURCE.apk" ]; then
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
                rm "apps/$APP_NAME/$APP_VER-$SOURCE.apk"
                ;;
            1)
                TASK="INSTALL_APP"
                return 1
                ;;
            2)
                return 1
                ;;
        esac
    else
        return 0
    fi
}

patchApp() {
    if [ ! -e "apps/$APP_NAME/$APP_VER.apk" ]; then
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
                if .patchName == $PATCH_NAME then
                    "-O=" +
                    .key + "=" +
                    (
                        .value |
                        if . != null then
                            . | tostring
                        else
                            empty
                        end
                    )
                else
                    empty
                end
            )
        '
    )

    echo -e "Root Access: $ROOT_ACCESS\nApp: $APP_NAME v$APP_VER\nArchitecture: $ARCH\nCLI: $CLI_FILE\nPatches: $PATCHES_FILE\nArguments: ${ARGUMENTS[*]}\n\nLogs:\n" > "$STORAGE/logs/patch_log.txt"

    java -jar "$CLI_FILE" patch \
        --continue-on-error --force --exclusive -p "$PATCHES_FILE" \
        --out="apps/$APP_NAME/$APP_VER-$SOURCE.apk" \
        "${ARGUMENTS[@]}" \
        --keystore="$STORAGE/morphe.keystore" \
        "apps/$APP_NAME/$APP_VER.apk" |&
        tee -a "$STORAGE/logs/patch_log.txt" |
        "${DIALOG[@]}" \
            --ok-label 'Continue' \
            --cursor-off-label \
            --programbox "Patching $APP_NAME $APP_VER" -1 -1
    EXIT_CODE=$?
    rm -rf "assets/morphe-data"
    tput civis

    if [ $EXIT_CODE -eq 3 ]; then
        notify msg "Something went wrong !!\nCheck the logs."
    fi

    if [ ! -f "apps/$APP_NAME/$APP_VER-$SOURCE.apk" ]; then
        notify msg "Patching failed !!\nInstallation Aborted."
        return 1
    fi
}

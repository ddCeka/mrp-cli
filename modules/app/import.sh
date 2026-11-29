#!/usr/bin/env bash

selectFile() {
    local ROOT_DIR="$STORAGE"
    local DIR="$ROOT_DIR"

    mkdir -p "$ROOT_DIR"

    while :; do
        local MAX_LENGTH=$(( $(tput cols) * 3 / 5 ))
        (( MAX_LENGTH < 20 )) && MAX_LENGTH=20

        local ITEMS=() MENU_ITEMS=() ITEM
        [[ "$DIR" != "$ROOT_DIR" ]] && ITEMS+=("...")

        readarray -t -O ${#ITEMS[@]} ITEMS < <(
            {
                for d in "$DIR"/*/; do
                    [[ -d "$d" ]] || continue
                    d=${d%/}
                    printf '%s/\n' "${d##*/}"
                done
                for f in "$DIR"/*.apk "$DIR"/*.apkm; do
                    [[ -f "$f" ]] || continue
                    printf '%s\n' "${f##*/}"
                done
            } | sort -u
        )

        if (( ${#ITEMS[@]} == 0 )); then
            notify msg "No APK or APKM files found in:\n$DIR"
            TASK="CHOOSE_APP"
            return 1
        fi

        for ITEM in "${ITEMS[@]}"; do
            MENU_ITEMS+=("$ITEM")
            if (( ${#ITEM} > MAX_LENGTH )); then
                MENU_ITEMS+=("${ITEM:0:MAX_LENGTH-11}…${ITEM: -10}")
            else
                MENU_ITEMS+=("$ITEM")
            fi
            MENU_ITEMS+=("$ITEM")
        done

        local DEFAULT_ITEM="${ITEMS[0]}"
        [[ "$DIR" != "$ROOT_DIR" && -n "${ITEMS[1]}" ]] && DEFAULT_ITEM="${ITEMS[1]}"

        local PICK
        PICK=$(
            "${DIALOG[@]}" \
                --title '| Import App |' \
                --no-tags \
                --item-help \
                --default-item "$DEFAULT_ITEM" \
                --menu "$NAVIGATION_HINT\n\nCurrent Path: $DIR" $(( $(tput lines) - 3 )) -1 15 \
                "${MENU_ITEMS[@]}" \
                2>&1 >/dev/tty
        ) || {
            TASK="CHOOSE_APP"
            return 1
        }

        [[ "$PICK" == "..." ]] && { DIR=$(dirname "$DIR"); continue; }
        [[ -d "$DIR/${PICK%/}" ]] && { DIR="$DIR/${PICK%/}"; continue; }

        SELECTED_FILE="$DIR/$PICK"
        return 0
    done
}

extractMeta() {
    local APP_INFO
    FILE_PATH="$SELECTED_FILE"

    if [[ "${SELECTED_FILE##*.}" == "apk" ]]; then
        notify info "Please Wait !!\nExtracting data from \"${FILE_PATH##*/}\""
        if ! APP_INFO=$(aapt2 dump badging "$FILE_PATH" 2>/dev/null); then
            notify msg "The Apk you selected is not valid. Download again and retry."
            return 1
        fi
        APP_EXT="apk"
        PKG_NAME=$(grep -oP "(?<=package: name=')[^']+" <<< "$APP_INFO")
        APP_NAME=$(grep -oP "(?<=application-label:')[^']+" <<< "$APP_INFO" | sed -E 's/[.: ]+/-/g')
        SELECTED_VERSION=$(grep -oP "(?<=versionName=')[^']+" <<< "$APP_INFO")
    else
        if ! APP_INFO=$(unzip -qqp "$FILE_PATH" info.json 2>/dev/null); then
            notify msg "The Bundle you selected is not valid. Download again and retry."
            return 1
        fi
        if jq -e --arg ARCH "$ARCH" '((.arches // []) | length > 0) and ((.arches // []) | index($ARCH) == null)' <<< "$APP_INFO" &> /dev/null; then
            notify msg "The selected Apk Bundle doesn't contain $ARCH lib.\nChoose another file."
            return 1
        fi
        APP_EXT="apkm"
        # shellcheck source=/dev/null
        source <(jq -r '
            "APP_NAME=\(.app_name // "" | @sh)",
            "PKG_NAME=\(.pname // "" | @sh)",
            "SELECTED_VERSION=\(.release_version // "" | @sh)"
        ' <<< "$APP_INFO")
        APP_NAME=$(printf '%s' "$APP_NAME" | sed -E 's/[.: ]+/-/g')
    fi

    if [[ -z "$PKG_NAME" || -z "$APP_NAME" || -z "$SELECTED_VERSION" ]]; then
        notify msg "Unable to extract complete metadata from the selected file."
        return 1
    fi
}

isVersionLower() {
    local SELECTED="$1" INSTALLED="$2"
    jq -ne --arg s "$SELECTED" --arg i "$INSTALLED" '
        def ver_parts: [splits("[^0-9]+") | select(length > 0) | tonumber];
        ($s | ver_parts) < ($i | ver_parts)
    ' &> /dev/null
}

importApp() {
    unset PKG_NAME APP_NAME APP_VER
    local SELECTED_FILE FILE_PATH APP_EXT SELECTED_VERSION INSTALLED_VERSION=""

    selectFile || return 1
    extractMeta || return 1

    APP_VER="${SELECTED_VERSION// /-}"

    if [[ "$ROOT_ACCESS" == true ]]; then
        getInstalledVersion
    fi

    if [[ "$ALLOW_APP_VERSION_DOWNGRADE" == "off" && -n "$INSTALLED_VERSION" ]] &&
        isVersionLower "$SELECTED_VERSION" "$INSTALLED_VERSION"; then
        notify msg "The selected version $SELECTED_VERSION is lower than version $INSTALLED_VERSION installed on your device.\nPlease select a higher version !!"
        return 1
    fi

    if ! "${DIALOG[@]}" \
        --title '| Proceed |' \
        --yes-label 'Import' \
        --no-label 'Back' \
        --yesno "The following data is extracted from the file you provided:\n\nApp Name    : $APP_NAME\nPackage Name: $PKG_NAME\nVersion     : $SELECTED_VERSION\n\nDo you want to proceed with this app?" -1 -1; then
        return 1
    fi

    mkdir -p "apps/$APP_NAME"
    rm -rf "apps/$APP_NAME"/*

    if ! cp "$FILE_PATH" "apps/$APP_NAME/$APP_VER.$APP_EXT"; then
        notify msg "Failed to copy file into workspace."
        return 1
    fi

    if [[ "$APP_EXT" == "apkm" ]]; then
        antisplitApp || return 1
    fi

    findPatchedApp || return 1
}

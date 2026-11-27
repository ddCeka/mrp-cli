#!/usr/bin/env bash

scrapeAppInfo() {
    local PAGE1 CANONICAL_URL URL1 PAGE2 URL2 URL3 VARIANT_INFO=() DL_URLS=()

    PAGE1=$("${CURL[@]}" -A "$USER_AGENT" "$APP_DL_URL")
    unset APP_DL_URL

    [[ -z "$PAGE1" ]] && { echo 2 >&2; exit 1; }

    CANONICAL_URL=$(pup -p --charset utf-8 'link[rel="canonical"] attr{href}' <<< "$PAGE1" 2>/dev/null)

    if grep -q "apk-download" <<< "$CANONICAL_URL"; then
        URL1="${CANONICAL_URL#https://www.apkmirror.com}"
    else
        if [[ "$PREFER_SPLIT_APK" == "on" ]]; then
            APP_FORMAT="BUNDLE"
        else
            APP_FORMAT="APK"
        fi

        readarray -t VARIANT_INFO < <(
            pup -p --charset utf-8 'div.variants-table json{}' <<< "$PAGE1" 2>/dev/null |
                jq -r \
                    --arg ARCH "$ARCH" \
                    --arg DPI "$DPI" \
                    --arg APP_FORMAT "$APP_FORMAT" '
                    [
                        .[].children[1:][].children |
                        if (.[1].text | test("universal|noarch|\($ARCH)")) and
                            (
                                .[3].text |
                                test("nodpi") or
                                (
                                    capture("(?<low>\\d+)-(?<high>\\d+)dpi") |
                                    (($DPI | tonumber) <= (.high | tonumber)) and (($DPI | tonumber) >= (.low | tonumber))
                                )
                            )
                        then
                            .[0].children
                        else
                            empty
                        end
                    ] |
                    if length != 0 then
                        [
                            if any(.[]; .[1].text == $APP_FORMAT) then
                                .[] | select(.[1].text == $APP_FORMAT) | [.[1].text, .[0].href]
                            else
                                .[] | [.[1].text, .[0].href]
                            end
                        ][-1][]
                    else
                        empty
                    end
                ' 2>/dev/null
        )

        (( ${#VARIANT_INFO[@]} < 2 )) && { echo 1 >&2; exit 1; }

        APP_FORMAT="${VARIANT_INFO[0]}"
        URL1="${VARIANT_INFO[1]}"
    fi
    echo 33

    PAGE2=$("${CURL[@]}" -A "$USER_AGENT" "https://www.apkmirror.com$URL1")
    readarray -t DL_URLS < <(pup -p --charset utf-8 'a.downloadButton attr{href}' <<< "$PAGE2" 2>/dev/null)

    if [[ "$APP_FORMAT" == "APK" ]]; then
        URL2="${DL_URLS[0]}"
    else
        URL2="${DL_URLS[-1]}"
    fi

    APP_SIZE=$(
        pup -p --charset utf-8 ':parent-of(:parent-of(svg[alt="APK file size"])) div text{}' <<< "$PAGE2" 2>/dev/null |
            sed -n 's/.*(//;s/ bytes.*//;s/,//gp' | head -n 1
    )
    [[ -z "$URL2" ]] && { echo 2 >&2; exit 1; }
    echo 66

    URL3=$(
        "${CURL[@]}" -A "$USER_AGENT" "https://www.apkmirror.com$URL2" |
            pup -p --charset UTF-8 'a:contains("here") attr{href}' 2>/dev/null | head -n 1
    )
    [[ -z "$URL3" ]] && { echo 2 >&2; exit 1; }

    APP_URL="https://www.apkmirror.com$URL3"
    setEnv APP_FORMAT "$APP_FORMAT" update "apps/$APP_NAME/.data"
    setEnv APP_SIZE "${APP_SIZE:-0}" update "apps/$APP_NAME/.data"
    setEnv APP_URL "$APP_URL" update "apps/$APP_NAME/.data"
    echo 100
}

fetchDownloadURL() {
    local EXIT_CODE DATA_MTIME NOW

    internet || return 1
    mkdir -p "apps/$APP_NAME"

    NOW=$(date +%s)
    DATA_MTIME=$(stat -c %Y "apps/$APP_NAME/.data" 2>/dev/null || echo 0)

    if [[ -n "$APP_URL" ]] && (( (NOW - DATA_MTIME) <= 300 )); then
        if [[ "$APP_FORMAT" == "BUNDLE" ]]; then
            APP_EXT="apkm"
        else
            APP_EXT="apk"
        fi
        return 0
    fi

    rm -f "apps/$APP_NAME/.data"

    EXIT_CODE=$(
        {
            scrapeAppInfo 2>&3 |
                "${DIALOG[@]}" --gauge "App    : $APP_NAME\nVersion: $APP_VER\n\nScraping Download Link..." -1 -1 0 2>&1 >/dev/tty
        } 3>&1
    )
    tput civis

    if [[ -s "apps/$APP_NAME/.data" ]]; then
        # shellcheck source=/dev/null
        source "apps/$APP_NAME/.data"
        if [[ -n "$APP_URL" ]]; then
            if [[ "$APP_FORMAT" == "BUNDLE" ]]; then
                APP_EXT="apkm"
            else
                APP_EXT="apk"
            fi
            return 0
        fi
    fi

    case "$EXIT_CODE" in
        1)
            notify msg "No apk or bundle found matching device architecture ($ARCH). Please select a different version."
            ;;
        *)
            notify msg "Unable to fetch link !!\nCheck your internet connection or Cloudflare protection. Disable VPN or change your network."
            ;;
    esac
    return 1
}

downloadAppFile() {
    local OUT_FILE="apps/$APP_NAME/$APP_VER.$APP_EXT"
    local CUR_SIZE INITIAL_PCT=0 SIZE_LABEL="Unknown"

    if [[ "$APP_SIZE" =~ ^[1-9][0-9]*$ ]]; then
        CUR_SIZE=$(stat -c %s "$OUT_FILE" 2>/dev/null || echo 0)
        INITIAL_PCT=$(( (CUR_SIZE * 100) / APP_SIZE ))
        SIZE_LABEL=$(numfmt --to=iec --format="%0.1f" "$APP_SIZE")
    fi

    "${WGET[@]}" "$APP_URL" -O "$OUT_FILE" 2>&1 |
        stdbuf -o0 grep -oE '[0-9]+%' |
        stdbuf -o0 tr -d '%' |
        "${DIALOG[@]}" \
            --gauge "File: $APP_NAME-$APP_VER.$APP_EXT\nSize: $SIZE_LABEL\n\nDownloading..." -1 -1 \
            "$INITIAL_PCT"
    tput civis

    CUR_SIZE=$(stat -c %s "$OUT_FILE" 2>/dev/null || echo 0)
    if [[ "$APP_SIZE" =~ ^[1-9][0-9]*$ ]]; then
        if (( CUR_SIZE != APP_SIZE )); then
            notify msg "Unable to complete download.\nPlease check your internet connection and retry."
            return 1
        fi
    elif (( CUR_SIZE == 0 )); then
        rm -f "$OUT_FILE"
        notify msg "Downloaded file is empty.\nPlease check your internet connection and retry."
        return 1
    fi
}

downloadApp() {
    local APP_FORMAT="" APP_EXT="" APP_SIZE=0 APP_URL="" EXISTING_SIZE

    if ! chooseVersion; then
        TASK="CHOOSE_APP"
        return 1
    fi

    findPatchedApp || return 1

    # shellcheck source=/dev/null
    [[ -f "apps/$APP_NAME/.data" ]] && source "apps/$APP_NAME/.data"

    EXISTING_SIZE=$(stat -c %s "apps/$APP_NAME/$APP_VER.apk" 2>/dev/null || echo 0)
    if [[ "$APP_SIZE" =~ ^[1-9][0-9]*$ ]] && (( EXISTING_SIZE == APP_SIZE )); then
        if "${DIALOG[@]}" \
            --title '| App Found |' \
            --defaultno \
            --yesno "Apk file already exists!!\nDo you want to download again?" -1 -1; then
            rm -rf "apps/$APP_NAME"
        else
            return 0
        fi
    elif [[ -d "apps/$APP_NAME/$APP_VER" ]]; then
        antisplitApp && return 0 || return 1
    else
        local MATCH_FOUND=false f
        for f in "apps/$APP_NAME/$APP_VER"*; do
            [[ -e "$f" ]] && { MATCH_FOUND=true; break; }
        done
        [[ "$MATCH_FOUND" == false ]] && rm -rf "apps/$APP_NAME"
    fi

    fetchDownloadURL || return 1
    downloadAppFile || return 1

    if [[ "$APP_FORMAT" == "BUNDLE" ]]; then
        antisplitApp || return 1
    fi
}

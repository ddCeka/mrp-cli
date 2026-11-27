#!/usr/bin/env bash

declare -A PAGES_CACHE
CURRENT_PAGE=1

fetchPage() {
    local PAGE_NUM="$1"

    [[ -n "${PAGES_CACHE[$PAGE_NUM]}" ]] && return 0

    if (( PAGE_NUM == 1 )); then
        notify info "Please Wait !!\nFinding versions list for $APP_NAME from apkmirror.com..."
    else
        notify info "Please Wait !!\nFetching page $PAGE_NUM..."
    fi

    local PAGE_CONTENT PARSED_PAGE
    PAGE_CONTENT=$("${CURL[@]}" -A "$USER_AGENT" "https://www.apkmirror.com/uploads/page/$PAGE_NUM/?appcategory=$APKMIRROR_APP_NAME" 2>/dev/null)

    PARSED_PAGE=$(
        pup -c 'div.widget_appmanager_recentpostswidget div.listWidget div:not([class]) json{}' <<< "$PAGE_CONTENT" 2>/dev/null |
            jq -c '[.[].children as $CHILDREN | {
                version: $CHILDREN[1].children[0].children[1].text,
                info: $CHILDREN[0].children[0].children[1].children[0].children[0].children[0]
            } | select(.version != null and .info.text != null and .info.href != null) | {
                version: .version,
                tag: (.info.text | ascii_downcase | if test("beta") then "[BETA]" elif test("alpha") then "[ALPHA]" else "[STABLE]" end),
                url: .info.href
            }]' 2>/dev/null
    )

    if [[ -z "$PARSED_PAGE" || "$PARSED_PAGE" == "[]" ]]; then
        notify msg "Unable to fetch versions !!\nCheck your internet connection, disable VPN, or try again later."
        return 1
    fi

    PAGES_CACHE[$PAGE_NUM]="$PARSED_PAGE"
    return 0
}

findStoredApkVersion() {
    local FILE BASENAME
    for FILE in "apps/$APP_NAME/"*.apk; do
        [[ -f "$FILE" ]] || continue
        BASENAME="${FILE##*/}"
        [[ "$BASENAME" == *-* ]] && continue
        printf '%s' "${BASENAME%.apk}"
        return 0
    done
    return 1
}

buildRecommendedList() {
    local STORED_VER="$1"
    readarray -t RECOMMENDED_LIST < <(
        jq -nrc --arg PKG "$PKG_NAME" --arg STORED "$STORED_VER" --argjson PATCHES "$AVAILABLE_PATCHES" '
            ($PATCHES[] | select(.pkgName == $PKG) | .versions // []) as $REC |
            (
                if $STORED != "" then
                    [{
                        ver: $STORED,
                        tag: (["[RECENT]"] + (if ($REC | index($STORED)) != null then ["[RECOMMENDED]"] else [] end) | join(""))
                    }]
                else
                    []
                end
            ) + [
                if ($REC | length) > 0 then
                    $REC | reverse | .[] | select(. != $STORED) | {
                        ver: .,
                        tag: "[RECOMMENDED]"
                    }
                else
                    empty
                end
            ] |
            .[] | ({version: .ver, tag: .tag, url: null} | tostring), "\(.ver)|\(.tag)"
        '
    )
}

chooseVersion() {
    unset APP_VER APP_DL_URL
    internet || return 1

    local STORED_VER="" VIEW="RECOMMENDED" SELECTED_VERSION EXIT_CODE ACTION
    local RECOMMENDED_LIST=() PAGE_LIST=() MENU_LIST=()

    STORED_VER=$(findStoredApkVersion)
    buildRecommendedList "$STORED_VER"

    (( ${#RECOMMENDED_LIST[@]} == 0 )) && VIEW="MORE"

    while true; do
        if [[ "$VIEW" == "RECOMMENDED" ]]; then
            SELECTED_VERSION=$(
                "${DIALOG[@]}" \
                    --title '| Recommended Versions |' \
                    --no-tags \
                    --column-separator "|" \
                    --ok-label 'Select' \
                    --cancel-label 'Back' \
                    --extra-button \
                    --extra-label 'More versions' \
                    --menu "$NAVIGATION_HINT" -1 -1 0 \
                    "${RECOMMENDED_LIST[@]}" 2>&1 >/dev/tty
            )
            EXIT_CODE=$?

            case "$EXIT_CODE" in
                0)
                    APP_VER=$(jq -nrc --argjson V "$SELECTED_VERSION" '$V.version | gsub(" "; "")')
                    APP_DL_URL="https://www.apkmirror.com${APKMIRROR_APP_URL}${APKMIRROR_APP_NAME}-${APP_VER//./-}-release/"
                    return 0
                    ;;
                3)
                    VIEW="MORE"
                    continue
                    ;;
                *)
                    TASK="CHOOSE_APP"
                    return 1
                    ;;
            esac
        else
            if ! fetchPage "$CURRENT_PAGE"; then
                if (( ${#RECOMMENDED_LIST[@]} > 0 )); then
                    VIEW="RECOMMENDED"
                    continue
                fi
                TASK="CHOOSE_APP"
                return 1
            fi

            readarray -t PAGE_LIST < <(
                jq -rc --arg PKG_NAME "$PKG_NAME" --argjson AVAILABLE_PATCHES "$AVAILABLE_PATCHES" '
                    (($AVAILABLE_PATCHES[] | select(.pkgName == $PKG_NAME) | .versions) // []) as $SUPPORTED |
                    .[] | .version as $V |
                    (if ($SUPPORTED | index($V)) != null then .tag = "[RECOMMENDED]" else . end) |
                    tostring, "\(.version)|\(.tag)"
                ' <<< "${PAGES_CACHE[$CURRENT_PAGE]}"
            )

            MENU_LIST=()
            (( CURRENT_PAGE > 1 )) && MENU_LIST+=('{"action":"prev"}' '<<<<<')
            MENU_LIST+=("${PAGE_LIST[@]}")
            MENU_LIST+=('{"action":"next"}' '>>>>>')

            SELECTED_VERSION=$(
                "${DIALOG[@]}" \
                    --title "| Version Selection Menu (Page $CURRENT_PAGE) |" \
                    --no-tags \
                    --column-separator "|" \
                    --ok-label 'Select' \
                    --cancel-label 'Back' \
                    --menu "$NAVIGATION_HINT" -1 -1 0 \
                    "${MENU_LIST[@]}" 2>&1 >/dev/tty
            )
            EXIT_CODE=$?

            if (( EXIT_CODE != 0 )); then
                if (( ${#RECOMMENDED_LIST[@]} > 0 )); then
                    VIEW="RECOMMENDED"
                    continue
                fi
                TASK="CHOOSE_APP"
                return 1
            fi

            ACTION=$(jq -r '.action // empty' <<< "$SELECTED_VERSION" 2>/dev/null)
            case "$ACTION" in
                prev)
                    (( CURRENT_PAGE > 1 )) && (( CURRENT_PAGE-- ))
                    ;;
                next)
                    (( CURRENT_PAGE++ ))
                    ;;
                *)
                    APP_VER=$(jq -nrc --argjson V "$SELECTED_VERSION" '$V.version | gsub(" "; "")')
                    APP_DL_URL=$(jq -nrc --argjson V "$SELECTED_VERSION" '"https://www.apkmirror.com" + $V.url')
                    return 0
                    ;;
            esac
        fi
    done
}

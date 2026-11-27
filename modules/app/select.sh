#!/usr/bin/env bash

chooseApp() {
    local PREVIOUS_APP SELECTED_APP EXIT_CODE
    fetchAssets || return 1

    PREVIOUS_APP="$APP_NAME"
    unset PKG_NAME APP_NAME APKMIRROR_APP_NAME APKMIRROR_APP_URL

    SELECTED_APP=$(
        "${DIALOG[@]}" \
            --title '| App Selection Menu |' \
            --no-tags \
            --ok-label 'Select' \
            --cancel-label 'Back' \
            --help-button \
            --help-label 'Import' \
            --default-item "$SELECTED_APP" \
            --menu "$NAVIGATION_HINT" -1 -1 0 \
            "${APPS_LIST[@]}" \
            2>&1 >/dev/tty
    )
    EXIT_CODE=$?

    case "$EXIT_CODE" in
        0)
            # shellcheck source=/dev/null
            source <(jq -nr --argjson SELECTED_APP "$SELECTED_APP" '
                $SELECTED_APP |
                "PKG_NAME=\(.pkgName | @sh)",
                "APP_NAME=\(.appName | @sh)",
                "APKMIRROR_APP_URL=\(.appUrl | @sh)",
                "APKMIRROR_APP_NAME=\(.apkmirrorAppName | @sh)"
            ')
            TASK="DOWNLOAD_APP"
            ;;
        1)
            return 1
            ;;
        2)
            TASK="IMPORT_APP"
            ;;
        *)
            return 1
            ;;
    esac

    if [[ "$APP_NAME" != "$PREVIOUS_APP" ]]; then
        unset VERSIONS_LIST PAGES_CACHE
        declare -gA PAGES_CACHE
        CURRENT_PAGE=1
    fi
}

#!/usr/bin/bash

changeSource() {
    local SELECTED_SOURCE SOURCES_INFO=()

    if [[ ! -f "sources.json" ]]; then
        notify msg "sources.json not found !!"
        return 1
    fi

    readarray -t SOURCES_INFO < <(
        jq -r --arg SOURCE "$SOURCE" '
            .[]? |
            select(.source != null and .source != "") |
            .source |
            ., (if . == $SOURCE then "on" else "off" end)
        ' sources.json 2>/dev/null
    )

    if (( ${#SOURCES_INFO[@]} == 0 )); then
        notify msg "No valid patch sources found in sources.json."
        return 1
    fi

    SELECTED_SOURCE=$(
        "${DIALOG[@]}" \
            --title '| Source Selection Menu |' \
            --no-cancel \
            --no-items \
            --ok-label 'Done' \
            --radiolist "$NAVIGATION_HINT\n$SELECTION_HINT" -1 -1 0 \
            "${SOURCES_INFO[@]}" 2>&1 >/dev/tty
    ) || return 0

    [[ -z "$SELECTED_SOURCE" || "$SOURCE" == "$SELECTED_SOURCE" ]] && return 0

    SOURCE="$SELECTED_SOURCE"
    setEnv SOURCE "$SOURCE" update config/.config
    unset AVAILABLE_PATCHES APPS_INFO APPS_LIST ENABLED_PATCHES VERSIONS_LIST PAGES_CACHE
    CURRENT_PAGE=1
}

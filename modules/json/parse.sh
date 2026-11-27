#!/usr/bin/env bash

parsePatchesJson() {
    local CLI_STATUS f

    while [[ ! -e "assets/$SOURCE/patches-$PATCHES_VERSION.json" ]]; do
        if [[ -n "$JSON_URL" ]]; then
            parseJsonFromAPI || true
            continue
        fi
        parseJsonFromCLI | "${DIALOG[@]}" --gauge "Please Wait!!\nParsing JSON file for $SOURCE patches from CLI Output.\nThis might take some time." -1 -1 0
        CLI_STATUS=${PIPESTATUS[0]}
        tput civis
        if [[ $CLI_STATUS -ne 0 ]] || [[ ! -s "assets/$SOURCE/patches-$PATCHES_VERSION.json" ]]; then
            rm -f "assets/$SOURCE/patches-$PATCHES_VERSION.json"
            notify msg "Failed to parse patches from CLI output."
            return 1
        fi
    done

    [[ -n "$AVAILABLE_PATCHES" ]] || AVAILABLE_PATCHES=$(jq -rc '.' "assets/$SOURCE/patches-$PATCHES_VERSION.json")
    [[ -n "$ENABLED_PATCHES" ]] || ENABLED_PATCHES=$(jq -erc '.' "$STORAGE/logs/$SOURCE-patches.json" 2>/dev/null || echo '[]')

    while [[ ${#APPS_LIST[@]} -eq 0 ]]; do
        if [[ -e "assets/$SOURCE/apps-$PATCHES_VERSION.json" ]]; then
            if ! jq -e '.[0].appUrl' "assets/$SOURCE/apps-$PATCHES_VERSION.json" &> /dev/null; then
                rm -f "assets/$SOURCE/apps-$PATCHES_VERSION.json"
                fetchAppsInfo || return 1
            fi
            readarray -t APPS_LIST < <(
                jq -rc '
                    reduce .[] as $APP_INFO (
                        [];
                        if any(.[]; .[1] == $APP_INFO.appName) then
                            . += [[$APP_INFO, "\($APP_INFO.appName) [\($APP_INFO.pkgName)]"]] |
                            .[-2] |= (.[0] as $APP_INFO | .[1] as $APP_NAME | [$APP_INFO, "\($APP_NAME) [\($APP_INFO.pkgName)]"])
                        else
                            . += [[$APP_INFO, $APP_INFO.appName]]
                        end
                    ) |
                    .[][]
                ' "assets/$SOURCE/apps-$PATCHES_VERSION.json"
            )
        fi
        if (( ${#APPS_LIST[@]} == 0 )); then
            unset APPS_LIST
            for f in "assets/$SOURCE"/apps-*.json; do
                [[ -e "$f" ]] && rm -f "$f"
            done
            fetchAppsInfo || return 1
        fi
    done
}

#!/usr/bin/env bash

main() {
    local THEME MAIN MENU_ENTRY=()

    mkdir -p "config"
    setEnv SOURCE "Morphe" init config/.config
    setEnv LIGHT_THEME "off" init config/.config
    setEnv PREFER_SPLIT_APK "on" init config/.config
    setEnv PREFER_STRIP_LIB "off" init config/.config
    setEnv LAUNCH_APP_AFTER_MOUNT "off" init config/.config
    setEnv ALLOW_APP_VERSION_DOWNGRADE "off" init config/.config
    # shellcheck source=/dev/null
    source config/.config

    mkdir -p "assets" "apps" "$STORAGE" "$STORAGE/logs" "$STORAGE/patched"

    if [[ "$ROOT_ACCESS" == true ]]; then
        MENU_ENTRY=(7 "Unmount Patched app")
    fi

    [[ "$LIGHT_THEME" == "on" ]] && THEME="LIGHT" || THEME="DARK"
    if [[ -f "config/.DIALOGRC_$THEME" ]]; then
        export DIALOGRC="config/.DIALOGRC_$THEME"
    fi

    while true; do
        MAIN=$(
            "${DIALOG[@]}" \
                --title '| Main Menu |' \
                --ok-label 'Select' \
                --cancel-label 'Exit' \
                --menu "$NAVIGATION_HINT" -1 -1 0 \
                1 "Patch App" \
                2 "Update Assets" \
                3 "Change Source" \
                4 "Configure" \
                5 "Delete Assets" \
                6 "Delete Apps" \
                "${MENU_ENTRY[@]}" \
                2>&1 >/dev/tty
        ) || break

        case "$MAIN" in
            1)
                initiateWorkflow
                ;;
            2)
                if fetchAssetsInfo; then
                    fetchAssets
                fi
                ;;
            3)
                changeSource
                ;;
            4)
                configure
                ;;
            5)
                deleteAssets
                ;;
            6)
                deleteApps
                ;;
            7)
                unmountApp
                ;;
        esac
    done
}

tput civis
ROOT_ACCESS="${1:-false}"

MODULES=()
readarray -d '' -t MODULES < <(find modules -type f -name "*.sh" -print0 | sort -z)
for MODULE in "${MODULES[@]}"; do
    # shellcheck source=/dev/null
    source "$MODULE"
done
unset MODULES MODULE

trap terminate SIGTERM SIGINT SIGABRT
main || terminate 1
terminate "$?"

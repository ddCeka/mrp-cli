#!/usr/bin/bash

main() {

    setEnv SOURCE "Morphe" init config/.config
    setEnv LIGHT_THEME "off" init config/.config
    setEnv PREFER_SPLIT_APK "on" init config/.config
    setEnv LAUNCH_APP_AFTER_MOUNT "off" init config/.config
    setEnv ALLOW_APP_VERSION_DOWNGRADE "off" init config/.config
    source config/.config

    mkdir -p "assets" "apps" "$STORAGE" "$STORAGE/logs" "$STORAGE/patched"

    [ "$ROOT_ACCESS" == true ] && MENU_ENTRY=(7 "Unmount Patched app")

    [ "$LIGHT_THEME" == "on" ] && THEME="LIGHT" || THEME="DARK"
    export DIALOGRC="config/.DIALOGRC_$THEME"

    while true; do
        MAIN=$(
            "${DIALOG[@]}" \
                --title '| Main Menu |' \
                --ok-label 'Select' \
                --cancel-label 'Exit' \
                --menu "$NAVIGATION_HINT" -1 -1 0 1 "Patch App" 2 "Update Assets" 3 "Change Source" 4 "Configure" 5 "Delete Assets" 6 "Delete Apps" "${MENU_ENTRY[@]}" \
                2>&1 > /dev/tty
        ) || break
        case "$MAIN" in
            1)
                initiateWorkflow
                ;;
            2)
                fetchAssetsInfo || break
                fetchAssets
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
ROOT_ACCESS="$1"

for MODULE in $(find modules -type f -name "*.sh"); do
    source "$MODULE"
done

trap terminate SIGTERM SIGINT SIGABRT
main || terminate 1
terminate "$?"

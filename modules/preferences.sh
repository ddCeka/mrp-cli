#!/usr/bin/bash

configure() {
    local CONFIG_KEYS CONFIG_OPTS UPDATED_CONFIG KEY SELECTED STATE THEME EXIT_CODE

    CONFIG_KEYS=(
        "LIGHT_THEME"
        "PREFER_SPLIT_APK"
        "PREFER_STRIP_LIB"
        "LAUNCH_APP_AFTER_MOUNT"
        "ALLOW_APP_VERSION_DOWNGRADE"
    )

    CONFIG_OPTS=()
    for KEY in "${CONFIG_KEYS[@]}"; do
        CONFIG_OPTS+=("$KEY" "${!KEY:-off}")
    done

    readarray -t UPDATED_CONFIG < <(
        "${DIALOG[@]}" \
            --title '| Configure |' \
            --no-items \
            --separate-output \
            --no-cancel \
            --ok-label 'Save' \
            --checklist "$NAVIGATION_HINT\n$SELECTION_HINT" -1 -1 -1 \
            "${CONFIG_OPTS[@]}" \
            2>&1 >/dev/tty
    )
    EXIT_CODE=${PIPESTATUS[0]}

    # Do not overwrite config if dialog exited abnormally (e.g., ESC)
    (( EXIT_CODE != 0 )) && return 0

    for KEY in "${CONFIG_KEYS[@]}"; do
        STATE="off"
        for SELECTED in "${UPDATED_CONFIG[@]}"; do
            if [[ "$SELECTED" == "$KEY" ]]; then
                STATE="on"
                break
            fi
        done
        setEnv "$KEY" "$STATE" update config/.config
    done

    # shellcheck source=/dev/null
    source config/.config

    [[ "$LIGHT_THEME" == "on" ]] && THEME="LIGHT" || THEME="DARK"
    if [[ -f "config/.DIALOGRC_$THEME" ]]; then
        export DIALOGRC="config/.DIALOGRC_$THEME"
    fi
}

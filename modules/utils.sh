#!/usr/bin/bash

SRC="$HOME/.config/mrp"
# shellcheck source=/dev/null
source "$SRC/config/.info"

terminate() {
    killall -9 java dialog wget curl &> /dev/null
    [[ -n "$SRC" ]] && rm -rf -- "$SRC/assets/morphe-data"
    tput cnorm
    clear
    exit "${1:-0}"
}

setEnv() {
    local KEY="$1" VALUE="$2" MODE="$3" FILE="$4"
    [[ -f "$FILE" ]] || : > "$FILE"

    if ! grep -q "^${KEY}=" "$FILE"; then
        printf '%s=%q\n' "$KEY" "$VALUE" >> "$FILE"
    elif [[ "$MODE" == "update" ]]; then
        local ESCAPED
        printf -v ESCAPED '%q' "$VALUE"
        sed -i "s|^${KEY}=.*|${KEY}=${ESCAPED//&/\\&}|" "$FILE"
    fi
}

notify() {
    dialog --backtitle "Mrp ${VERSION}" --"$1"box "$2" 12 45
}

internet() {
    if [[ "${INTERNET_ACCESS:-true}" == false ]]; then
        notify msg "Offline mode is enabled (-i).\n\nRestart without -i to use network features."
        return 1
    fi
    if ! ping -c 1 google.com &> /dev/null; then
        notify msg "No Internet Connection available.\n\nConnect to Internet and try again later."
        return 1
    fi
}

#!/usr/bin/env bash

fetchAssetsInfo() {
    unset CLI_VERSION CLI_URL CLI_SIZE PATCHES_VERSION PATCHES_URL PATCHES_SIZE JSON_URL
    local VERSION PATCHES_API_URL REPO="" VERSION_URL="" REMAINING
    local CLI_DATA PATCHES_DATA

    # shellcheck source=/dev/null
    source "$SRC/config/.info"
    internet || return 1

    REMAINING=$("${CURL[@]}" "https://api.github.com/rate_limit" 2>/dev/null | jq -r '.resources.core.remaining // empty' 2>/dev/null)
    if [[ ! "$REMAINING" =~ ^[0-9]+$ ]] || (( REMAINING <= 5 )); then
        notify msg "Unable to check for update.\nGitHub API rate limit reached or unreachable.\nTry again later."
        return 1
    fi

    mkdir -p "assets/$SOURCE"
    rm -f "assets/$SOURCE/.data" "assets/.data"

    notify info "Fetching Assets Info..."

    if ! CLI_DATA=$(
        "${CURL[@]}" "https://api.github.com/repos/MorpheApp/morphe-desktop/releases/latest" |
            jq -r '
                select(.tag_name != null) |
                "CLI_VERSION=\(.tag_name | @sh)",
                (
                    .assets[]? |
                    select(.name | endswith(".jar")) |
                    "CLI_URL=\(.browser_download_url | @sh)",
                    "CLI_SIZE=\(.size | tostring | @sh)"
                )
            ' 2>/dev/null
    ) || [[ -z "$CLI_DATA" ]]; then
        notify msg "Unable to fetch latest CLI info from API!!\nRetry later."
        return 1
    fi

    # shellcheck source=/dev/null
    source <(
        jq -r --arg SOURCE "$SOURCE" '
            .[] | select(.source == $SOURCE) |
            "REPO=\(.repository // "" | @sh)",
            "JSON_URL=\(.api.json // "" | @sh)",
            "VERSION_URL=\(.api.version // "" | @sh)"
        ' sources.json
    )

    if [[ -z "$REPO" ]]; then
        notify msg "Repository configuration missing for source: $SOURCE"
        return 1
    fi

    if [[ -n "$VERSION_URL" ]]; then
        VERSION=$("${CURL[@]}" "$VERSION_URL" 2>/dev/null | jq -r '.version // empty' 2>/dev/null)
        if [[ -z "$VERSION" ]]; then
            notify msg "Unable to fetch latest version from API!!\nRetry later."
            return 1
        fi
        PATCHES_API_URL="https://api.github.com/repos/$REPO/releases/tags/$VERSION"
    else
        PATCHES_API_URL="https://api.github.com/repos/$REPO/releases/latest"
    fi

    if ! PATCHES_DATA=$(
        "${CURL[@]}" "$PATCHES_API_URL" |
            jq -r '
                (if type == "array" then .[0] else . end) |
                select(.tag_name != null) |
                "PATCHES_VERSION=\(.tag_name | @sh)",
                (
                    .assets[]? |
                    select(.name | endswith(".mpp")) |
                    "PATCHES_URL=\(.browser_download_url | @sh)",
                    "PATCHES_SIZE=\(.size | tostring | @sh)"
                )
            ' 2>/dev/null
    ) || [[ -z "$PATCHES_DATA" ]]; then
        notify msg "Unable to fetch latest Patches info from API!!\nRetry later."
        return 1
    fi

    printf '%s\n' "$CLI_DATA" > "assets/.data"
    printf '%s\n' "$PATCHES_DATA" > "assets/$SOURCE/.data"
    [[ -n "$JSON_URL" ]] && setEnv JSON_URL "$JSON_URL" init "assets/$SOURCE/.data"

    # shellcheck source=/dev/null
    source "assets/.data"
    # shellcheck source=/dev/null
    source "assets/$SOURCE/.data"

    if [[ -z "$CLI_URL" || -z "$PATCHES_URL" ]]; then
        rm -f "assets/.data" "assets/$SOURCE/.data"
        notify msg "Incomplete release assets returned by GitHub API.\nRetry later."
        return 1
    fi
}

downloadAssetWithGauge() {
    local URL="$1" OUT_FILE="$2" EXPECTED_SIZE="$3" LABEL="$4"
    local CTR=2 CUR_SIZE INITIAL_PCT SIZE_TEXT

    if [[ ! "$EXPECTED_SIZE" =~ ^[1-9][0-9]*$ ]]; then
        notify msg "Invalid file size reported for $LABEL."
        return 1
    fi

    SIZE_TEXT=$(numfmt --to=iec --format="%0.1f" "$EXPECTED_SIZE")

    while true; do
        CUR_SIZE=$(stat -c %s "$OUT_FILE" 2>/dev/null || echo 0)
        (( CUR_SIZE == EXPECTED_SIZE )) && return 0

        if (( CTR <= 0 )); then
            rm -f "$OUT_FILE"
            notify msg "Unable to download $LABEL completely.\n\nRetry or change your network."
            return 1
        fi
        ((--CTR))

        INITIAL_PCT=$(( (CUR_SIZE * 100) / EXPECTED_SIZE ))
        "${WGET[@]}" "$URL" -O "$OUT_FILE" 2>&1 |
            stdbuf -o0 grep -oE '[0-9]+%' |
            stdbuf -o0 tr -d '%' |
            "${DIALOG[@]}" --gauge "File    : $LABEL\nSize    : $SIZE_TEXT\n\nDownloading..." -1 -1 "$INITIAL_PCT"
        tput civis
    done
}

fetchAssets() {
    local f
    # shellcheck source=/dev/null
    source "$SRC/config/.info"

    if [[ -s "assets/.data" && -s "assets/$SOURCE/.data" ]]; then
        # shellcheck source=/dev/null
        source "assets/.data"
        # shellcheck source=/dev/null
        source "assets/$SOURCE/.data"
    else
        fetchAssetsInfo || return 1
    fi

    CLI_FILE="assets/CLI-$CLI_VERSION.jar"
    if [[ ! -e "$CLI_FILE" ]]; then
        for f in assets/CLI-*; do
            [[ -e "$f" ]] && rm -f "$f"
        done
    fi

    downloadAssetWithGauge "$CLI_URL" "$CLI_FILE" "$CLI_SIZE" "CLI-$CLI_VERSION.jar" || return 1

    PATCHES_FILE="assets/$SOURCE/patches-$PATCHES_VERSION.mpp"
    if [[ ! -e "$PATCHES_FILE" ]]; then
        for f in "assets/$SOURCE"/patches-*; do
            [[ -e "$f" ]] && rm -f "$f"
        done
    fi

    downloadAssetWithGauge "$PATCHES_URL" "$PATCHES_FILE" "$PATCHES_SIZE" "patches-$PATCHES_VERSION.mpp" || return 1

    parsePatchesJson || return 1
}

deleteAssets() {
    if "${DIALOG[@]}" \
        --title '| Delete Assets |' \
        --defaultno \
        --yesno "Please confirm to delete the assets.\nIt will delete the CLI and patches." -1 -1; then
        unset CLI_VERSION CLI_URL CLI_SIZE PATCHES_VERSION PATCHES_URL PATCHES_SIZE JSON_URL
        rm -rf assets
        mkdir -p assets
    fi
}

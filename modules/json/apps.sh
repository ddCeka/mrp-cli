#!/usr/bin/env bash

fetchAppsInfo() {
    local PAYLOAD PARSED_APPS CURL_EXIT JQ_EXIT f
    local API_URL="${APKMIRROR_API_URL:-https://www.apkmirror.com/wp-json/apkm/v1/app_exists/}"
    local AUTH_HEADER="${APKMIRROR_AUTH_HEADER:-Authorization: Basic YXBpLXRvb2xib3gtZm9yLWdvb2dsZS1wbGF5OkNiVVcgQVVMZyBNRVJXIHU4M3IgS0s0SCBEbmJL}"

    notify info "Fetching apps info from apkmirror.com..."

    PAYLOAD=$(
        jq -nc --argjson AVAILABLE_PATCHES "$AVAILABLE_PATCHES" '
            {
                "pnames": [
                    $AVAILABLE_PATCHES[].pkgName |
                    select(. != null and . != "")
                ]
            }
        '
    ) || return 1

    PARSED_APPS=$(
        "${CURL[@]}" "$API_URL" \
            -A "$USER_AGENT" \
            -H 'Accept: application/json' \
            -H 'Content-Type: application/json' \
            -H "$AUTH_HEADER" \
            -d "$PAYLOAD" |
            jq -ce '
                [
                    .data[]? |
                    select(.exists == true and .app.name != null and .app.link != null) |
                    {
                        "pkgName": .pname,
                        "appName": (
                            .app.name |
                            sub("( -)|( &amp;)|:"; ""; "g") |
                            sub("[()\\|]"; ""; "g") |
                            sub(" *[-, ] *"; "-"; "g") |
                            sub("-Wear-OS|-Android-Automotive"; ""; "g") |
                            split("-")[:4] |
                            join("-")
                        ),
                        "appUrl": .app.link,
                        "apkmirrorAppName": (
                            .app.link |
                            sub("-wear-os|-android-automotive"; "") |
                            (capture("/(?<slug>[^/]+)/?$").slug // "")
                        )
                    }
                ] |
                select(length > 0)
            ' 2>/dev/null
    )
    CURL_EXIT=${PIPESTATUS[0]}
    JQ_EXIT=${PIPESTATUS[1]}

    if (( CURL_EXIT == 0 && JQ_EXIT == 0 )) && [[ -n "$PARSED_APPS" ]]; then
        mkdir -p "assets/$SOURCE"
        for f in "assets/$SOURCE"/apps-*.json; do
            [[ -e "$f" ]] && rm -f "$f"
        done
        printf '%s\n' "$PARSED_APPS" > "assets/$SOURCE/apps-$PATCHES_VERSION.json"
        return 0
    fi

    if [[ -n "$TASK" ]]; then
        "${DIALOG[@]}" \
            --extra-button \
            --extra-label "Import" \
            --msgbox "API request failed for apkmirror.com.\nTry again later..." -1 -1
        [[ $? -eq 3 ]] && TASK="IMPORT_APP"
    else
        notify msg "API request failed for apkmirror.com.\nTry again later..."
    fi
    return 1
}

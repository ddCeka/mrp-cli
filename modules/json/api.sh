#!/usr/bin/env bash

parseJsonFromAPI() {
    local CURL_EXIT JQ_EXIT

    notify info "Please Wait!!\nParsing JSON file for $SOURCE patches from API."

    AVAILABLE_PATCHES=$(
        "${CURL[@]}" "$JSON_URL" |
            jq -ce \
                --arg STRING "$STRING" \
                --arg NUMBER "$NUMBER" \
                --arg BOOLEAN "$BOOLEAN" \
                --arg STRINGARRAY "$STRINGARRAY" '
                (if type == "object" and has("patches") then .patches else . end) |
                select(type == "array") |
                map(
                    (if has("use") then . else .use = (.default // false) end) |
                    (
                        if (.compatiblePackages | type) == "array" then
                            .compatiblePackages = (
                                .compatiblePackages | map({
                                    key: (.packageName // .name),
                                    value: (
                                        (.targets // .versions // []) |
                                        map(if type == "object" then .version else . end) |
                                        map(select(. != null))
                                    )
                                }) | from_entries
                            )
                        else
                            .
                        end
                    )
                ) |
                reduce .[] as $ITEM (
                    [{
                        "pkgName": null,
                        "versions": [],
                        "patches": { "recommended": [], "optional": [] },
                        "options": []
                    }];

                    ($ITEM.name) as $PATCH |
                    ($ITEM.use == true) as $USE |

                    (
                        ($ITEM.options // []) |
                        map(
                            . + { "patchName": $PATCH } |
                            .type |= (
                                (. // "") | tostring |
                                if test("List") then
                                    $STRINGARRAY
                                elif test("Boolean") then
                                    $BOOLEAN
                                elif test("Long|Int|Float") then
                                    $NUMBER
                                else
                                    $STRING
                                end
                            ) |
                            .values |= (
                                if . == null then
                                    []
                                elif type == "object" then
                                    [to_entries[] | "\(.value | tostring) (\(.key))"]
                                elif type == "array" then
                                    map(tostring)
                                else
                                    []
                                end
                            )
                        )
                    ) as $OPTIONS |

                    (
                        if ($ITEM.compatiblePackages | type) == "object" then
                            [$ITEM.compatiblePackages | to_entries[] | { "name": .key, "versions": (.value // []) }]
                        else
                            [{ "name": null, "versions": [] }]
                        end
                    ) as $COMPATIBLE_PKGS |

                    reduce $COMPATIBLE_PKGS[] as { name: $PKG_NAME, versions: $VERSIONS } (
                        .;
                        (
                            if any(.[]; .pkgName == $PKG_NAME) then
                                .
                            else
                                .[0:-1] + [{
                                    "pkgName": $PKG_NAME,
                                    "versions": [],
                                    "patches": { "recommended": [], "optional": [] },
                                    "options": []
                                }] + .[-1:]
                            end
                        ) |
                        map(
                            if .pkgName == $PKG_NAME then
                                .versions |= ((. + $VERSIONS) | unique | sort) |
                                .patches |= (
                                    if $USE then
                                        .recommended += [$PATCH]
                                    else
                                        .optional += [$PATCH]
                                    end
                                ) |
                                .options += $OPTIONS
                            else
                                .
                            end
                        )
                    )
                ) |
                select(length > 0)
            ' 2>/dev/null
    )
    CURL_EXIT=${PIPESTATUS[0]}
    JQ_EXIT=${PIPESTATUS[1]}

    if (( CURL_EXIT != 0 || JQ_EXIT != 0 )) || [[ -z "$AVAILABLE_PATCHES" ]]; then
        unset JSON_URL AVAILABLE_PATCHES
        return 1
    fi

    mkdir -p "assets/$SOURCE"
    printf '%s\n' "$AVAILABLE_PATCHES" > "assets/$SOURCE/patches-$PATCHES_VERSION.json"
}

#!/usr/bin/env bash

parseJsonFromCLI() {
    local VERSIONS_RAW PATCHES_RAW

    echo 10
    VERSIONS_RAW=$(java -jar "$CLI_FILE" list-versions "$PATCHES_FILE" -u 2>/dev/null) || return 1

    echo 45
    PATCHES_RAW=$(java -jar "$CLI_FILE" list-patches "$PATCHES_FILE" -iopd 2>/dev/null) || return 1

    echo 75
    AVAILABLE_PATCHES=$(
        jq -nc \
            --arg VERSIONS_RAW "$VERSIONS_RAW" \
            --arg PATCHES_RAW "$PATCHES_RAW" \
            --arg STRING "$STRING" \
            --arg NUMBER "$NUMBER" \
            --arg BOOLEAN "$BOOLEAN" \
            --arg STRINGARRAY "$STRINGARRAY" '

            def clean: sub("^INFO: "; "");

            (
                [
                    $VERSIONS_RAW | clean | split("\n\n")[] |
                    select(length > 0) |
                    split("\n") |
                    (.[0] | sub("^.*: "; "")) as $pkg |
                    (
                        .[1:] |
                        map(sub("^\t"; "")) |
                        if length == 0 or .[0] == "Any" then
                            []
                        else
                            [ .[] | capture("^(?<v>.*) \\(").v ] | sort
                        end
                    ) as $vers |
                    {
                        "pkgName": $pkg,
                        "versions": $vers,
                        "patches": { "recommended": [], "optional": [] },
                        "options": []
                    }
                ] + [{
                    "pkgName": null,
                    "versions": [],
                    "patches": { "recommended": [], "optional": [] },
                    "options": []
                }]
            ) as $base_packages |

            [
                $PATCHES_RAW | clean | split("\n\nName: ")[] |
                select(length > 0) |
                (if startswith("Name: ") then . else "Name: " + . end) |

                (split("\nOptions:\n")) as $parts |
                ($parts[0] | split("\n")) as $header |
                ($parts[1] // "") as $opts_block |

                ($header | map(select(startswith("Name: ")) | sub("^Name: "; "")) | .[0]) as $patch_name |
                ($header | map(select(startswith("Enabled: ")) | sub("^Enabled: "; "")) | .[0] == "true") as $enabled |
                (
                    $header |
                    map(select(startswith("\tPackage name: ")) | sub("^\tPackage name: "; "") | gsub(" "; "")) |
                    if length == 0 then [null] else . end
                ) as $compat_pkgs |

                (
                    if $opts_block == "" then
                        []
                    else
                        [
                            $opts_block |
                            gsub("(?m)^\t"; "") |
                            split("\n\nTitle")[] |
                            select(length > 0) |
                            (if startswith("Title") or startswith(":") then . else "Title" + . end) |
                            split("\n") as $olines |

                            ($olines | map(select(startswith("Key: ")) | sub("^Key: "; "") | gsub(" "; "")) | .[0]) as $key |
                            ($olines | map(select(test("^(Title)?: ")) | sub("^(Title)?: "; "")) | .[0]) as $title |
                            ($olines | map(select(startswith("Required: ")) | sub("^Required: "; "")) | .[0] == "true") as $req |
                            ($olines | map(select(startswith("Default: ")) | sub("^Default: "; "")) | .[0] // "") as $raw_def |
                            ($olines | map(select(startswith("Type: ")) | sub("^Type: "; "") | gsub(" "; "")) | .[0] // "") as $raw_type |

                            (
                                $raw_type |
                                if test("List") then $STRINGARRAY
                                elif test("Boolean") then $BOOLEAN
                                elif test("Long|Int|Float") then $NUMBER
                                else $STRING
                                end
                            ) as $mapped_type |

                            (
                                if $raw_def == "" then
                                    null
                                elif $mapped_type == $NUMBER then
                                    ($raw_def | tonumber? // null)
                                elif $mapped_type == $BOOLEAN then
                                    ($raw_def == "true")
                                elif $mapped_type == $STRINGARRAY then
                                    ($raw_def | gsub("(?<a>[^,\\[\\] ]+)"; "\"" + .a + "\"") | fromjson? // [])
                                else
                                    $raw_def
                                end
                            ) as $parsed_def |

                            (
                                $olines |
                                map(select(startswith("\t")) | sub("^\t"; ""))
                            ) as $values |

                            (
                                $olines |
                                map(select(
                                    (startswith("Key: ") | not) and
                                    (test("^(Title)?: ") | not) and
                                    (startswith("Required: ") | not) and
                                    (startswith("Default: ") | not) and
                                    (startswith("Type: ") | not) and
                                    (startswith("Possible values:") | not) and
                                    (startswith("\t") | not)
                                )) |
                                join("\\n") |
                                sub("^Description: "; "")
                            ) as $desc |

                            {
                                "patchName": $patch_name,
                                "key": $key,
                                "title": $title,
                                "description": $desc,
                                "required": $req,
                                "type": $mapped_type,
                                "default": $parsed_def,
                                "values": $values
                            }
                        ]
                    end
                ) as $parsed_opts |

                {
                    "patchName": $patch_name,
                    "enabled": $enabled,
                    "pkgs": $compat_pkgs,
                    "options": $parsed_opts
                }
            ] as $patches |

            reduce $patches[] as $p (
                $base_packages;
                reduce $p.pkgs[] as $target (
                    .;
                    map(
                        if .pkgName == $target then
                            .patches |= (
                                if $p.enabled then
                                    .recommended += [$p.patchName]
                                else
                                    .optional += [$p.patchName]
                                end
                            ) |
                            .options += $p.options
                        else
                            .
                        end
                    )
                )
            )
            '
    ) || return 1

    mkdir -p "assets/$SOURCE"
    printf '%s\n' "$AVAILABLE_PATCHES" > "assets/$SOURCE/patches-$PATCHES_VERSION.json"
    echo 100
}

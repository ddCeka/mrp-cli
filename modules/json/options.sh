#!/usr/bin/env bash

editOptions() {
    local OPTIONS_JSON OPTIONS_LIST SELECTED_OPTION CURRENT_VALUE TYPE DESCRIPTION
    local VALUES ALLOWED_VALUES NEW_VALUE EXIT_CODE TEMP_FILE UPDATED_OPTIONS UPDATED_PATCHES

    OPTIONS_JSON=$(
        jq -nc \
            --arg PKG_NAME "$PKG_NAME" \
            --argjson ENABLED_PATCHES "$ENABLED_PATCHES" '
            ($ENABLED_PATCHES[] | select(.pkgName == $PKG_NAME) | .options) // []
        '
    )

    [[ "$OPTIONS_JSON" == '[]' ]] && return 0

    readarray -t OPTIONS_LIST < <(
        jq -r '
            .[] |
            ({ "key": .key, "patchName": .patchName } | tostring),
            .title
        ' <<< "$OPTIONS_JSON"
    )

    while true; do
        SELECTED_OPTION=$(
            "${DIALOG[@]}" \
                --title '| Select Option Key |' \
                --no-tags \
                --ok-label 'Edit' \
                --cancel-label 'Done' \
                --help-button \
                --help-label 'Back' \
                --default-item "$SELECTED_OPTION" \
                --menu "$NAVIGATION_HINT" -1 -1 0 \
                "${OPTIONS_LIST[@]}" 2>&1 >/dev/tty
        )
        EXIT_CODE=$?

        case "$EXIT_CODE" in
            0) ;;
            1) break ;;
            *)
                TASK="MANAGE_PATCHES"
                return 1
                ;;
        esac

        CURRENT_VALUE=()
        readarray -t CURRENT_VALUE < <(
            jq -r --arg SELECTED_OPTION "$SELECTED_OPTION" '
                ($SELECTED_OPTION | fromjson) as $SEL |
                .[] |
                select(.key == $SEL.key and .patchName == $SEL.patchName) |
                .value |
                if type == "array" then .[]
                elif . != null then tostring
                else empty
                end
            ' <<< "$OPTIONS_JSON"
        )

        TYPE=""
        DESCRIPTION=""
        # shellcheck source=/dev/null
        source <(
            jq -r \
                --arg PKG_NAME "$PKG_NAME" \
                --arg SELECTED_OPTION "$SELECTED_OPTION" \
                --argjson AVAILABLE_PATCHES "$AVAILABLE_PATCHES" '
                ($SELECTED_OPTION | fromjson) as $SEL |
                $AVAILABLE_PATCHES[] |
                select(.pkgName == $PKG_NAME or .pkgName == null) |
                .options[] |
                select(.key == $SEL.key and .patchName == $SEL.patchName) |
                "TYPE=\(.type | @sh)",
                "DESCRIPTION=\(.description // "No description available." | @sh)"
            '
        )

        VALUES=()
        readarray -t VALUES < <(
            jq -r \
                --arg PKG_NAME "$PKG_NAME" \
                --arg SELECTED_OPTION "$SELECTED_OPTION" \
                --arg CURRENT_VAL "${CURRENT_VALUE[0]:-}" \
                --argjson AVAILABLE_PATCHES "$AVAILABLE_PATCHES" '
                ($SELECTED_OPTION | fromjson) as $SEL |
                $AVAILABLE_PATCHES[] |
                select(.pkgName == $PKG_NAME or .pkgName == null) |
                .options[] |
                select(.key == $SEL.key and .patchName == $SEL.patchName) |
                .values // [] |
                if length == 0 then
                    empty
                elif any(.[]; sub(" \\(.*$"; "") == $CURRENT_VAL) then
                    .[] | ., (if sub(" \\(.*$"; "") == $CURRENT_VAL then "on" else "off" end)
                else
                    (.[] | ., "off"),
                    (if $CURRENT_VAL != "" then ("\($CURRENT_VAL) (Custom)", "on") else empty end)
                end
            '
        )

        while true; do
            NEW_VALUE=()

            if [[ "$TYPE" == "$BOOLEAN" ]] || (( ${#VALUES[@]} > 0 )); then
                if [[ "$TYPE" != "$BOOLEAN" ]]; then
                    ALLOWED_VALUES=("${VALUES[@]}" "Custom Value" "off")
                elif [[ "${CURRENT_VALUE[0]}" == "true" ]]; then
                    ALLOWED_VALUES=("true" "on" "false" "off")
                else
                    ALLOWED_VALUES=("true" "off" "false" "on")
                fi

                local PICKED_VAL
                PICKED_VAL=$(
                    "${DIALOG[@]}" \
                        --title '| Choose Option Value |' \
                        --no-items \
                        --ok-label 'Done' \
                        --cancel-label 'Cancel' \
                        --help-button \
                        --help-label 'Description' \
                        --radiolist "$NAVIGATION_HINT\n$SELECTION_HINT" -1 -1 0 \
                        "${ALLOWED_VALUES[@]}" 2>&1 >/dev/tty
                )
                EXIT_CODE=$?

                case "$EXIT_CODE" in
                    0)
                        PICKED_VAL=${PICKED_VAL%% (*}
                        if [[ "$PICKED_VAL" != "Custom Value" ]]; then
                            NEW_VALUE=("$PICKED_VAL")
                        fi
                        ;;
                    2)
                        "${DIALOG[@]}" \
                            --title '| Option Description |' \
                            --msgbox "Value Type : $TYPE\nDescription: $DESCRIPTION" -1 -1
                        continue
                        ;;
                    *)
                        break
                        ;;
                esac
            fi

            if (( ${#NEW_VALUE[@]} == 0 )); then
                tput cnorm
                if [[ "$TYPE" == "$STRINGARRAY" ]]; then
                    TEMP_FILE=$(mktemp)
                    (( ${#CURRENT_VALUE[@]} > 0 )) && printf '%s\n' "${CURRENT_VALUE[@]}" > "$TEMP_FILE"

                    local RAW_ARRAY
                    RAW_ARRAY=$(
                        "${DIALOG[@]}" \
                            --title '| Edit Option Value |' \
                            --help-button \
                            --help-label 'Description' \
                            --editbox "$TEMP_FILE" -1 -1 \
                            2>&1 >/dev/tty
                    )
                    EXIT_CODE=$?
                    rm -f "$TEMP_FILE"
                    [[ -n "$RAW_ARRAY" ]] && readarray -t NEW_VALUE <<< "$RAW_ARRAY"
                else
                    local RAW_SINGLE
                    RAW_SINGLE=$(
                        "${DIALOG[@]}" \
                            --title '| Edit Option Value |' \
                            --help-button \
                            --help-label 'Description' \
                            --inputbox "Enter $TYPE\nLeave empty to set as null" -1 -1 \
                            "${CURRENT_VALUE[*]}" \
                            2>&1 >/dev/tty
                    )
                    EXIT_CODE=$?
                    [[ -n "$RAW_SINGLE" ]] && NEW_VALUE=("$RAW_SINGLE")
                fi
                tput civis

                case "$EXIT_CODE" in
                    0) ;;
                    2)
                        "${DIALOG[@]}" \
                            --title '| Option Description |' \
                            --msgbox "Value Type : $TYPE\n# Each line represents an individual value.\nDescription: $DESCRIPTION" -1 -1
                        continue
                        ;;
                    *)
                        break
                        ;;
                esac
            fi

            if [[ "${NEW_VALUE[*]}" == "${CURRENT_VALUE[*]}" ]] && (( ${#NEW_VALUE[@]} == ${#CURRENT_VALUE[@]} )); then
                break
            fi

            if [[ "$TYPE" == "$NUMBER" ]] && (( ${#NEW_VALUE[@]} > 0 )) && [[ ! "${NEW_VALUE[0]}" =~ ^-?[0-9]+(\.[0-9]+)?$ ]]; then
                notify msg "This field must contain a valid number."
                continue
            fi

            if UPDATED_OPTIONS=$(
                jq -ec \
                    --arg SELECTED_OPTION "$SELECTED_OPTION" \
                    --arg TYPE "$TYPE" \
                    --arg STRING "$STRING" \
                    --arg NUMBER "$NUMBER" \
                    --arg BOOLEAN "$BOOLEAN" \
                    --arg STRINGARRAY "$STRINGARRAY" '
                    ($SELECTED_OPTION | fromjson) as $SEL |
                    map(
                        if .key == $SEL.key and .patchName == $SEL.patchName then
                            .value |= (
                                $ARGS.positional |
                                if length == 0 then
                                    null
                                elif $TYPE == $STRINGARRAY then
                                    .
                                elif $TYPE == $BOOLEAN then
                                    (.[0] | toboolean)
                                elif $TYPE == $NUMBER then
                                    (.[0] | tonumber)
                                else
                                    (.[0] | tostring)
                                end
                            )
                        else
                            .
                        end
                    )
                ' --args "${NEW_VALUE[@]}" <<< "$OPTIONS_JSON" 2>/dev/null
            ); then
                OPTIONS_JSON="$UPDATED_OPTIONS"
            fi
            break
        done
    done

    UPDATED_PATCHES=$(
        jq -c \
            --arg PKG_NAME "$PKG_NAME" \
            --argjson ENABLED_PATCHES "$ENABLED_PATCHES" '
            . as $OPTIONS_JSON |
            $ENABLED_PATCHES |
            map(
                if .pkgName == $PKG_NAME then
                    .options |= $OPTIONS_JSON
                else
                    .
                end
            )
        ' <<< "$OPTIONS_JSON"
    )

    mkdir -p "$STORAGE/logs"
    printf '%s\n' "$UPDATED_PATCHES" > "$STORAGE/logs/$SOURCE-patches.json"
    ENABLED_PATCHES="$UPDATED_PATCHES"
}

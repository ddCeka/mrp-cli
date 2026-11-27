#!/usr/bin/env bash

managePatches() {
    local ENABLED_PATCHES_LIST=() BUTTON_TEXT PATCHES_ARRAY=() UPDATED_PATCHES CHOICES EXIT_CODE

    readarray -t ENABLED_PATCHES_LIST < <(
        jq -nrc --arg PKG_NAME "$PKG_NAME" --argjson AVAILABLE_PATCHES "$AVAILABLE_PATCHES" --argjson ENABLED_PATCHES "$ENABLED_PATCHES" '
            if ($ENABLED_PATCHES | any(.[]; .pkgName == $PKG_NAME)) then
                $ENABLED_PATCHES[] | select(.pkgName == $PKG_NAME) | .patches[]
            else
                $AVAILABLE_PATCHES[] | select(.pkgName == $PKG_NAME or .pkgName == null) | .patches.recommended[]
            end
        '
    )

    BUTTON_TEXT="Enable All"

    while true; do
        PATCHES_ARRAY=()
        readarray -t PATCHES_ARRAY < <(
            jq -nrc \
                --arg PKG_NAME "$PKG_NAME" \
                --argjson AVAILABLE_PATCHES "$AVAILABLE_PATCHES" '
                $AVAILABLE_PATCHES[] |
                select(.pkgName == $PKG_NAME or .pkgName == null) |
                .patches |
                .recommended[], .optional[] |
                . as $PATCH |
                if ($ARGS.positional | index($PATCH)) != null then
                    $PATCH, "on"
                else
                    $PATCH, "off"
                end
            ' --args "${ENABLED_PATCHES_LIST[@]}"
        )

        if (( ${#PATCHES_ARRAY[@]} == 0 )); then
            notify msg "No compatible patches found for $APP_NAME ($PKG_NAME)."
            TASK="CHOOSE_APP"
            return 1
        fi

        CHOICES=$(
            "${DIALOG[@]}" \
                --title '| Patch Selection Menu |' \
                --no-items \
                --separate-output \
                --ok-label 'Done' \
                --cancel-label "$BUTTON_TEXT" \
                --help-button \
                --help-label "Back" \
                --checklist "$NAVIGATION_HINT\n$SELECTION_HINT" -1 -1 0 \
                "${PATCHES_ARRAY[@]}" 2>&1 >/dev/tty
        )
        EXIT_CODE=$?

        if (( EXIT_CODE == 0 || EXIT_CODE == 1 )); then
            if [[ -n "$CHOICES" ]]; then
                readarray -t ENABLED_PATCHES_LIST <<< "$CHOICES"
            else
                ENABLED_PATCHES_LIST=()
            fi
        fi

        case "$EXIT_CODE" in
            0)
                if (( ${#ENABLED_PATCHES_LIST[@]} == 0 )); then
                    notify msg "No patches enabled!!\nPatches selection cannot be empty. Enable at least one patch to continue."
                    continue
                fi
                break
                ;;
            1)
                if [[ "$BUTTON_TEXT" == "Recommended" ]]; then
                    readarray -t ENABLED_PATCHES_LIST < <(
                        jq -nrc --arg PKG_NAME "$PKG_NAME" --argjson AVAILABLE_PATCHES "$AVAILABLE_PATCHES" '
                            $AVAILABLE_PATCHES[] | select(.pkgName == $PKG_NAME or .pkgName == null) | .patches.recommended[]
                        '
                    )
                    BUTTON_TEXT="Enable All"
                elif [[ "$BUTTON_TEXT" == "Enable All" ]]; then
                    readarray -t ENABLED_PATCHES_LIST < <(
                        jq -nrc --arg PKG_NAME "$PKG_NAME" --argjson AVAILABLE_PATCHES "$AVAILABLE_PATCHES" '
                            $AVAILABLE_PATCHES[] | select(.pkgName == $PKG_NAME or .pkgName == null) | .patches | .recommended[], .optional[]
                        '
                    )
                    BUTTON_TEXT="Disable All"
                elif [[ "$BUTTON_TEXT" == "Disable All" ]]; then
                    ENABLED_PATCHES_LIST=()
                    BUTTON_TEXT="Recommended"
                fi
                ;;
            *)
                TASK="CHOOSE_APP"
                return 1
                ;;
        esac
    done

    clear

    UPDATED_PATCHES=$(
        jq -nc --arg PKG_NAME "$PKG_NAME" --argjson AVAILABLE_PATCHES "$AVAILABLE_PATCHES" --argjson ENABLED_PATCHES "$ENABLED_PATCHES" '
            [
                $AVAILABLE_PATCHES[] |
                select(.pkgName == $PKG_NAME or .pkgName == null) |
                .options[]
            ] as $AVAILABLE_OPTIONS |
            $ENABLED_PATCHES |
            if any(.[]; .pkgName == $PKG_NAME) then
                .
            else
                . += [{"pkgName": $PKG_NAME}]
            end |
            map(
                if .pkgName == $PKG_NAME then
                    .patches |= [$ARGS.positional[] | select(length > 0)] |
                    .options |= (
                        . as $SAVED_OPTIONS | [
                            $AVAILABLE_OPTIONS[] |
                            . as $OPTION |
                            .patchName as $PATCH_NAME |
                            if ($ARGS.positional | index($PATCH_NAME)) != null then
                                .title as $TITLE |
                                .key as $KEY |
                                .default as $DEFAULT |
                                {
                                    "title": $TITLE,
                                    "patchName": $PATCH_NAME,
                                    "key": $KEY,
                                    "value": (($SAVED_OPTIONS[]? | select(.key == $KEY and .patchName == $PATCH_NAME) | .value) // $DEFAULT)
                                }
                            else
                                empty
                            end
                        ]
                    )
                else
                    .
                end
            )
        ' --args "${ENABLED_PATCHES_LIST[@]}"
    )

    mkdir -p "$STORAGE/logs"
    printf '%s\n' "$UPDATED_PATCHES" > "$STORAGE/logs/$SOURCE-patches.json"
    ENABLED_PATCHES="$UPDATED_PATCHES"
}

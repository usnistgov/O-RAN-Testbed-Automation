#!/bin/bash
#
# NIST-developed software is provided by NIST as a public service. You may use,
# copy, and distribute copies of the software in any medium, provided that you
# keep intact this entire notice. You may improve, modify, and create derivative
# works of the software or any portion of the software, and you may copy and
# distribute such modifications or works. Modified works should carry a notice
# stating that you changed the software and should note the date and nature of
# any such change. Please explicitly acknowledge the National Institute of
# Standards and Technology as the source of the software.
#
# NIST-developed software is expressly provided "AS IS." NIST MAKES NO WARRANTY
# OF ANY KIND, EXPRESS, IMPLIED, IN FACT, OR ARISING BY OPERATION OF LAW,
# INCLUDING, WITHOUT LIMITATION, THE IMPLIED WARRANTY OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE, NON-INFRINGEMENT, AND DATA ACCURACY. NIST
# NEITHER REPRESENTS NOR WARRANTS THAT THE OPERATION OF THE SOFTWARE WILL BE
# UNINTERRUPTED OR ERROR-FREE, OR THAT ANY DEFECTS WILL BE CORRECTED. NIST DOES
# NOT WARRANT OR MAKE ANY REPRESENTATIONS REGARDING THE USE OF THE SOFTWARE OR
# THE RESULTS THEREOF, INCLUDING BUT NOT LIMITED TO THE CORRECTNESS, ACCURACY,
# RELIABILITY, OR USEFULNESS OF THE SOFTWARE.
#
# You are solely responsible for determining the appropriateness of using and
# distributing the software and you assume all risks associated with its use,
# including but not limited to the risks and costs of program errors, compliance
# with applicable laws, damage to or loss of data, programs or equipment, and
# the unavailability or interruption of operation. This software is not intended
# to be used in any situation where a failure could cause risk of injury or
# damage to property. The software developed by NIST employees is not subject to
# copyright protection within the United States.

if ! command -v curl >/dev/null || ! command -v jq >/dev/null; then
    echo "ERROR: curl and jq are required." >&2
    exit 1
fi

URL="http://${ZMQ_CHANNEL_EMULATOR_HTTP_HOST:-127.0.0.1}:${ZMQ_CHANNEL_EMULATOR_HTTP_PORT:-49161}"
declare -A LABELS=(
    [enabled]="Enable path"
    [path_loss_linked]="Link uplink and downlink path loss"
    [downlink_path_loss_db]="Downlink path loss [dB]"
    [uplink_path_loss_db]="Uplink path loss [dB]"
    [uplink_awgn_enabled]="Enable uplink AWGN"
    [uplink_awgn_snr_db]="Uplink AWGN SNR [dB]"
    [downlink_awgn_enabled]="Enable downlink AWGN"
    [downlink_awgn_snr_db]="Downlink AWGN SNR [dB]"
    [slow_down_ratio]="Time slowdown ratio"
)

request() {
    local ENDPOINT=$1 RESPONSE STATUS MESSAGE
    shift
    if ! RESPONSE=$(curl --noproxy '*' -sS --connect-timeout 2 --max-time 8 -w $'\n%{http_code}' "$URL/$ENDPOINT" "$@"); then
        echo "ERROR: Cannot reach the ZeroMQ Channel Emulator at $URL." >&2
        return 1
    fi
    STATUS=${RESPONSE##*$'\n'}
    RESPONSE=${RESPONSE%$'\n'*}
    if [ "$STATUS" != "200" ]; then
        MESSAGE=$(jq -er '.error // empty' <<<"$RESPONSE" 2>/dev/null) || MESSAGE=""
        echo "ERROR: HTTP $STATUS${MESSAGE:+: $MESSAGE}" >&2
        return 1
    fi
    printf '%s\n' "$RESPONSE"
}

update_settings() {
    local ENDPOINT=$1 SETTINGS=$2 DATA=$3 FIELD CURRENT INPUT
    local ORIGINAL_DATA=$DATA
    shift 3
    echo "Press Enter to keep a value. Use true or false for on or off."
    for FIELD in "$@"; do
        CURRENT=$(jq -r --arg FIELD "$FIELD" '.[$FIELD]' <<<"$SETTINGS")
        read -r -p "${LABELS[$FIELD]} [$CURRENT]: " INPUT || return 1
        if [ -n "$INPUT" ]; then
            if ! DATA=$(jq -c --arg FIELD "$FIELD" --arg INPUT "$INPUT" '.[$FIELD] = ($INPUT | fromjson)' <<<"$DATA" 2>/dev/null); then
                echo "ERROR: Invalid value for ${LABELS[$FIELD]}." >&2
                return 1
            fi
        fi
    done
    if [ "$DATA" != "$ORIGINAL_DATA" ]; then
        request "$ENDPOINT" -H 'Content-Type: application/json' --data "$DATA" >/dev/null
    fi
}

show_summary() {
    local FIRST PATH_STATUS LINKED UL_LOSS DL_LOSS AWGN
    jq -r '
        def status: if . then "Enabled" else "Off" end;
        "Time slowdown ratio: \(.slow_down_ratio)",
        (. as $state | .cell_numbers[] as $number | .cells[$number | tostring] as $cell |
            "", "Cell \($number)",
            "Uplink AWGN: \($cell.uplink_awgn_enabled | status) (\($cell.uplink_awgn_snr_db) dB)",
            (["UE", "Path", "Linked", "UL Loss", "DL Loss", "DL AWGN"] | @tsv),
            ($state.ue_numbers[] as $ue | $cell.ues[$ue | tostring] |
                [$ue, (.enabled | status), (if .path_loss_linked then "Yes" else "No" end),
                 "\(.uplink_path_loss_db) dB", "\(.downlink_path_loss_db) dB",
                 "\(.downlink_awgn_enabled | status) (\(.downlink_awgn_snr_db) dB)"] | @tsv))
    ' <<<"$STATE" | while IFS=$'\t' read -r FIRST PATH_STATUS LINKED UL_LOSS DL_LOSS AWGN; do
        if [ -n "$PATH_STATUS" ]; then
            printf '%-4s %-9s %-7s %-20s %-20s %s\n' "$FIRST" "$PATH_STATUS" "$LINKED" "$UL_LOSS" "$DL_LOSS" "$AWGN"
        else
            printf '%s\n' "$FIRST"
        fi
    done
}

STATE=$(request state) || exit 1
if ! jq -e '.version == 1 and (.cell_numbers | length > 0) and (.ue_numbers | length > 0)' >/dev/null 2>&1 <<<"$STATE"; then
    echo "ERROR: $URL did not return a channel emulator configuration." >&2
    exit 1
fi
CELL=$(jq -r '.cell_numbers[0]' <<<"$STATE")
UE=$(jq -r '.ue_numbers[0]' <<<"$STATE")

while true; do
    echo
    echo "ZeroMQ Channel Emulator (Cell $CELL, UE $UE)"
    echo "1) View configuration summary"
    echo "2) View configuration (JSON)"
    echo "3) Select cell and UE"
    echo "4) Configure path"
    echo "5) Configure uplink AWGN for this cell"
    echo "6) Configure downlink AWGN for this UE"
    echo "7) Set time slowdown ratio"
    echo "8) Save scenario"
    echo "9) Load scenario"
    echo "10) Restore default settings"
    echo "0) Exit"
    read -r -p "Select an option: " OPTION || break
    if [ "$OPTION" = "0" ]; then
        break
    fi
    STATE=$(request state) || exit 1
    CELL_SETTINGS=$(jq -c --arg CELL "$CELL" '.cells[$CELL]' <<<"$STATE")
    PATH_SETTINGS=$(jq -c --arg UE "$UE" '.ues[$UE]' <<<"$CELL_SETTINGS")
    case "$OPTION" in
    1)
        show_summary
        ;;
    2)
        jq . <<<"$STATE"
        ;;
    3)
        read -r -p "Cell ($(jq -r '.cell_numbers | join(", ")' <<<"$STATE")) [$CELL]: " NEW_CELL || break
        read -r -p "UE ($(jq -r '.ue_numbers | join(", ")' <<<"$STATE")) [$UE]: " NEW_UE || break
        NEW_CELL=${NEW_CELL:-$CELL}
        NEW_UE=${NEW_UE:-$UE}
        if jq -e --arg CELL "$NEW_CELL" --arg UE "$NEW_UE" '
            (.cell_numbers | map(tostring) | index($CELL) != null) and
            (.ue_numbers | map(tostring) | index($UE) != null)
        ' >/dev/null <<<"$STATE"; then
            CELL=$NEW_CELL
            UE=$NEW_UE
        else
            echo "Select a cell and UE from the listed numbers."
        fi
        ;;
    4)
        echo "When linked, changing either path loss changes both."
        update_settings path "$PATH_SETTINGS" "{\"cell\":$CELL,\"ue\":$UE}" enabled path_loss_linked downlink_path_loss_db uplink_path_loss_db
        ;;
    5)
        update_settings cell "$CELL_SETTINGS" "{\"cell\":$CELL}" uplink_awgn_enabled uplink_awgn_snr_db
        ;;
    6)
        update_settings ue "$PATH_SETTINGS" "{\"ue\":$UE}" downlink_awgn_enabled downlink_awgn_snr_db
        ;;
    7)
        update_settings general "$STATE" '{}' slow_down_ratio
        ;;
    8)
        read -r -p "Save scenario to: " FILE || break
        if [ -n "$FILE" ]; then
            if [ -e "$FILE" ]; then
                read -r -p "Overwrite $FILE? [y/N]: " CONFIRM || break
                if [[ "$CONFIRM" != [yY] ]]; then
                    continue
                fi
            fi
            jq . <<<"$STATE" >"$FILE"
        fi
        ;;
    9)
        read -r -p "Load scenario from: " FILE || break
        if [ -z "$FILE" ]; then
            continue
        fi
        if [ -f "$FILE" ] && [ -r "$FILE" ]; then
            request scenario -H 'Content-Type: application/json' --data-binary "@$FILE" >/dev/null
        else
            echo "Cannot read the scenario file."
        fi
        ;;
    10)
        read -r -p "Restore all generated defaults? [y/N]: " CONFIRM || break
        if [[ "$CONFIRM" = [yY] ]]; then
            request reset -H 'Content-Type: application/json' --data '{}' >/dev/null
        fi
        ;;
    *)
        echo "Select an option from the menu."
        ;;
    esac
done

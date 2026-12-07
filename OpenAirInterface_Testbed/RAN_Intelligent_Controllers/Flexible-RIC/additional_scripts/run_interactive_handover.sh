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

# Exit immediately if a command fails
set -e

SCRIPT_DIR=$(dirname "$(realpath "$0")")
REPO_DIR=$(realpath "$SCRIPT_DIR/../../../..")
OCUDU_DIR="$REPO_DIR/Next_Generation_Node_B"
OAI_DIR="$REPO_DIR/OpenAirInterface_Testbed/Next_Generation_Node_B"
RAN_TYPE=""
DU_NUMBERS=""
CU_LOG=""
DU_CONFIG_DIR=""
AMF_CONFIG=""
GUIDE_HANDOVER_CHANNEL="${GUIDE_HANDOVER_CHANNEL:-false}"

usage() {
    echo "Usage: $0 [--ran oai|ocudu] [--dus N[,N...]] [--du-config-dir DIR] [--cu-log FILE] [--amf-config FILE]"
}

while [ $# -gt 0 ]; do
    case "$1" in
    --ran)
        [ $# -ge 2 ] || {
            echo "ERROR: --ran requires a value."
            exit 1
        }
        RAN_TYPE="$2"
        shift 2
        ;;
    --dus)
        [ $# -ge 2 ] || {
            echo "ERROR: --dus requires a value."
            exit 1
        }
        DU_NUMBERS="$2"
        shift 2
        ;;
    --cu-log)
        [ $# -ge 2 ] || {
            echo "ERROR: --cu-log requires a value."
            exit 1
        }
        CU_LOG="$2"
        shift 2
        ;;
    --du-config-dir)
        [ $# -ge 2 ] || {
            echo "ERROR: --du-config-dir requires a value."
            exit 1
        }
        DU_CONFIG_DIR="$2"
        shift 2
        ;;
    --amf-config)
        [ $# -ge 2 ] || {
            echo "ERROR: --amf-config requires a value."
            exit 1
        }
        AMF_CONFIG="$2"
        shift 2
        ;;
    -h | --help)
        usage
        exit 0
        ;;
    *)
        echo "ERROR: Unknown argument: $1"
        usage
        exit 1
        ;;
    esac
done

if [[ -n "$RAN_TYPE" && "$RAN_TYPE" != "oai" && "$RAN_TYPE" != "ocudu" ]]; then
    echo "ERROR: Please select oai or ocudu for --ran." >&2
    exit 1
fi

du_numbers() {
    local file number
    for file in "$1"/split_du*."$2"; do
        [ -f "$file" ] || continue
        number=${file##*/split_du}
        number=${number%.*}
        if [[ "$number" =~ ^[0-9]+$ ]]; then
            echo "$number"
        fi
    done | sort -n
}

contains() {
    local VALUE=$1
    shift
    local ITEM
    for ITEM in "$@"; do
        if [ "$ITEM" = "$VALUE" ]; then
            return 0
        fi
    done
    return 1
}

echo "Use CU log to determine current UE IDs?"
echo "1: OCUDU"
echo "2: OpenAirInterface"
echo "3: No"
read -r -p "Selection: " SELECTION || exit 1
if [[ "$SELECTION:$RAN_TYPE" = 1:oai || "$SELECTION:$RAN_TYPE" = 2:ocudu ]]; then
    echo "ERROR: The selected CU log type must match --ran $RAN_TYPE." >&2
    exit 1
fi
case "$SELECTION" in
1) RAN_TYPE=ocudu ;;
2) RAN_TYPE=oai ;;
3)
    if [ -z "$RAN_TYPE" ]; then
        RANS=()
        [[ -z "$(du_numbers "${DU_CONFIG_DIR:-$OCUDU_DIR/configs}" yaml)" ]] || RANS+=(ocudu)
        [[ -z "$(du_numbers "${DU_CONFIG_DIR:-$OAI_DIR/configs}" conf)" ]] || RANS+=(oai)
        case "${#RANS[@]}" in
        0)
            echo "ERROR: No DU configurations found in ${DU_CONFIG_DIR:-$OCUDU_DIR/configs}/split_du*.yaml or ${DU_CONFIG_DIR:-$OAI_DIR/configs}/split_du*.conf." >&2
            exit 1
            ;;
        1) RAN_TYPE=${RANS[0]} ;;
        2)
            read -r -p "RAN implementation (ocudu/oai): " RAN_TYPE || exit 1
            if [[ "$RAN_TYPE" != ocudu && "$RAN_TYPE" != oai ]]; then
                echo "ERROR: Please select ocudu or oai." >&2
                exit 1
            fi
            ;;
        esac
    fi
    ;;
*)
    echo "ERROR: Please select 1, 2, or 3." >&2
    exit 1
    ;;
esac
if [ "$RAN_TYPE" = ocudu ]; then
    GNB_DIR="$OCUDU_DIR"
    EXT=yaml
    CU_LOG=${CU_LOG:-$GNB_DIR/logs/split_cu.log}
    AMF_CONFIG=${AMF_CONFIG:-$REPO_DIR/5G_Core_Network/configs/amf.yaml}
else
    GNB_DIR="$OAI_DIR"
    EXT=conf
    CU_LOG=${CU_LOG:-$GNB_DIR/logs/split_cu_stdout.txt}
fi
DU_CONFIG_DIR=${DU_CONFIG_DIR:-$GNB_DIR/configs}
LIST_UES=""
if [ "$SELECTION" != 3 ]; then
    LIST_UES="$GNB_DIR/additional_scripts/get_connected_ues.sh"
fi
if [ -n "$DU_NUMBERS" ]; then
    IFS=',' read -r -a DUS <<<"$DU_NUMBERS"
else
    mapfile -t DUS < <(du_numbers "$DU_CONFIG_DIR" "$EXT")
fi
if ((${#DUS[@]} == 0)); then
    echo "ERROR: No DU configurations found: $DU_CONFIG_DIR/split_du*.$EXT" >&2
    exit 1
fi
for du in "${DUS[@]}"; do
    if [ ! -f "$DU_CONFIG_DIR/split_du$du.$EXT" ]; then
        echo "ERROR: DU configuration not found: $DU_CONFIG_DIR/split_du$du.$EXT" >&2
        exit 1
    fi
done
if [ "$RAN_TYPE" = ocudu ]; then
    for file in "$DU_CONFIG_DIR/split_cu.yaml" "$AMF_CONFIG" "$CU_LOG"; do
        if [ ! -r "$file" ]; then
            echo "ERROR: Cannot read $file" >&2
            exit 1
        fi
    done
fi
echo "Please enter the current CU UE ID."
echo "Available DUs/cells: ${DUS[*]}"
echo "Enter q at either prompt to exit."

while true; do
    echo
    if [ -n "$LIST_UES" ]; then
        UE_STATE=$("$LIST_UES" "$CU_LOG") || exit 1
        echo "$UE_STATE"
        mapfile -t CURRENT_UES < <(sed -n 's/^DU [0-9][0-9]* UEs: //p' <<<"$UE_STATE" | tr -s ', ' '\n')
        if ((${#CURRENT_UES[@]} == 0)); then
            read -r -p "Press Enter to refresh or q to exit: " ANSWER || break
            [[ "$ANSWER" = q || "$ANSWER" = quit ]] && break
            continue
        fi
        echo
    fi
    read -r -p "Target UE number (Enter to refresh): " UE_NUMBER || break
    if [[ "$UE_NUMBER" = "q" || "$UE_NUMBER" = "quit" ]]; then
        break
    fi
    if [[ -n "$LIST_UES" ]] && ! contains "$UE_NUMBER" "${CURRENT_UES[@]}"; then
        echo "ERROR: Please enter a currently connected CU UE ID."
        continue
    elif [[ -z "$LIST_UES" && ! "$UE_NUMBER" =~ ^[1-9][0-9]*$ && "$RAN_TYPE:$UE_NUMBER" != ocudu:0 ]]; then
        echo "ERROR: Please enter a valid CU UE ID for $RAN_TYPE."
        continue
    fi

    read -r -p "Target DU/cell number: " TARGET_DU || break
    if [[ "$TARGET_DU" = "q" || "$TARGET_DU" = "quit" ]]; then
        break
    fi
    if ! contains "$TARGET_DU" "${DUS[@]}"; then
        echo "ERROR: DU/cell $TARGET_DU is not configured."
        continue
    fi

    COMMAND=(
        python3 "$SCRIPT_DIR/handover_request.py"
        --ran "$RAN_TYPE"
        --ue "$UE_NUMBER"
        --target-du "$TARGET_DU"
        --du-config-dir "$DU_CONFIG_DIR"
    )
    if [ "$RAN_TYPE" = "ocudu" ]; then
        COMMAND+=(--cu-log "$CU_LOG")
    fi
    if [ -n "$AMF_CONFIG" ]; then
        COMMAND+=(--amf-config "$AMF_CONFIG")
    fi
    if [ "$GUIDE_HANDOVER_CHANNEL" = "true" ]; then
        echo
        echo "Please ensure that cell $TARGET_DU is strong enough for UE $UE_NUMBER to synchronize while keeping the current serving cell usable."
        echo
        read -r -p "Press Enter to send the CONTROL handover request..." || break
    fi
    if ! "${COMMAND[@]}"; then
        echo "ERROR: Handover request failed."
    fi
done

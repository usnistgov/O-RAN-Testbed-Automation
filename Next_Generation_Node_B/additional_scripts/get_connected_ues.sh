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
if [ -n "${1:-}" ]; then
    CU_LOG=$1
elif pgrep -x "ocu" >/dev/null; then
    CU_LOG="$SCRIPT_DIR/../logs/split_cu.log"
else
    CU_LOG="$SCRIPT_DIR/../logs/gnb_stdout.txt"
fi
if [ ! -r "$CU_LOG" ]; then
    echo "ERROR: Cannot read OCUDU CU log: $CU_LOG" >&2
    exit 1
fi

shopt -s lastpipe
declare -A connected serving location du_index du_id pending
known=false
uncertain=false

sed -nE '
    /\[CU +\].*Built in .* mode using commit/s/.*/reset/p
    s/.*Added TNL connection to DU ([0-9]+).*/tnl \1/p
    s/.*Tx PDU du=([0-9]+) tid=[0-9]+: F1SetupResponse.*/up \1/p
    s/.* ue=([0-9]+) du_index=([0-9]+): Created new CU-CP UE.*/create \1 \2/p
    s/.*[RT]x PDU du=([0-9]+) ue=([0-9]+) .*: UEContextRelease(Command|Complete).*/release \2/p
    s/.*[RT]x PDU du=([0-9]+) ue=([0-9]+) .*/f1 \2 \1/p
    s/.* ue=([0-9]+) c-rnti=0x[[:xdigit:]]+: DCCH UL rrc(SetupComplete|ReestablishmentComplete).*/active \1/p
    s/.* ue=([0-9]+): "Intra CU Handover Target Routine" finished successfully.*/active \1/p
    s/.* ue=([0-9]+): "UE Removal Routine" finished successfully.*/release \1/p
    s/.*Removed DU ([0-9]+).*/down \1/p
    /CU-CP stopped successfully/s/.*/stop/p
' "$CU_LOG" | while read -r event id value; do
    case "$event" in
    reset | stop)
        connected=() serving=() location=() du_index=() du_id=() pending=()
        uncertain=false
        if [[ $event == stop ]]; then known=true; else known=false; fi
        ;;
    tnl) pending[$id]=1 ;;
    up)
        connected[$id]=1
        known=true
        # DU removal uses the CU's internal index. F1 setup reports the DU ID.
        if ((${#pending[@]} == 1)); then
            for idx in "${!pending[@]}"; do du_id[$idx]=$id; done
            pending=()
        fi
        ;;
    create)
        du_index[$id]=$value
        unset 'serving[$id]' 'location[$id]'
        ;;
    f1)
        location[$id]=$value
        idx=${du_index[$id]}
        if [[ -n $idx ]]; then
            du_id[$idx]=$value
            unset 'pending[$idx]'
        fi
        ;;
    active) serving[$id]=${location[$id]:-unknown} ;;
    release) unset 'serving[$id]' 'location[$id]' 'du_index[$id]' ;;
    down)
        du=${du_id[$id]}
        if [[ -n $du ]]; then
            unset 'connected[$du]'
        elif ((${#connected[@]})); then
            uncertain=true
        fi
        for ue in "${!du_index[@]}"; do
            if [[ ${du_index[$ue]} == "$id" ]]; then
                unset 'serving[$ue]' 'location[$ue]' 'du_index[$ue]'
            fi
        done
        unset 'pending[$id]' 'du_id[$id]'
        ;;
    esac
done

if [[ $known != true || $uncertain == true ]]; then
    echo "ERROR: Cannot determine connected DUs from the CU log: $CU_LOG" >&2
    exit 1
fi
for ue in "${!serving[@]}"; do
    if [[ ! ${connected[${serving[$ue]}]} ]]; then
        echo "ERROR: Cannot determine the serving DU for UE $ue." >&2
        exit 1
    fi
done
if ((${#connected[@]} == 0)); then
    echo "No connected DUs."
    exit 0
fi

ues=$(printf '%s\n' "${!serving[@]}" | sort -n)
for du in $(printf '%s\n' "${!connected[@]}" | sort -n); do
    printf 'DU %s UEs:' "$du"
    sep=' '
    for ue in $ues; do
        if [[ ${serving[$ue]} == "$du" ]]; then
            printf '%s%s' "$sep" "$ue"
            sep=', '
        fi
    done
    printf '\n'
done

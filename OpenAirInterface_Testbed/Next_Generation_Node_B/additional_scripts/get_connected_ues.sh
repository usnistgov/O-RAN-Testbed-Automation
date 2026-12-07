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
elif pgrep -f "[n]r-softmodem.*configs/split_cu[.]conf" >/dev/null; then
    CU_LOG="$SCRIPT_DIR/../logs/split_cu_stdout.txt"
else
    CU_LOG="$SCRIPT_DIR/../logs/gnb_stdout.txt"
fi
if [ ! -r "$CU_LOG" ]; then
    echo "ERROR: Cannot read OAI CU log: $CU_LOG" >&2
    exit 1
fi

shopt -s lastpipe
declare -A connected assoc cells serving target
known=false
uncertain=false

sed -nE '
    /Starting F1AP at CU/s/.*/reset/p
    s/.*Received F1 Setup Request from gNB_DU ([0-9]+).* on assoc_id ([0-9]+).*/assoc \2 \1/p
    s/.*DU ([0-9]+): Added cell ([0-9]+).*/cell \2 \1/p
    s/.*DU ([0-9]+) .*: sending F1 Setup Response.*/up \1/p
    s/.*F1AP.* for assoc_id ([0-9]+), removing endpoint.*/down \1/p
    s/.*UE ID ([0-9]+) RNTI [[:xdigit:]]+\) (Create UE context|Remove UE context|Send RRC Release).*/release \1/p
    s/.*cellID ([[:xdigit:]]+), UE ID ([0-9]+) RNTI [[:xdigit:]]+\) Received RRC(SetupComplete|ReestablishmentComplete|ReconfigurationComplete).*/\3 \2 \1/p
    s/.*Handover triggered for UE ([0-9]+)\/RNTI.*/prepare \1/p
    s/.*handover for UE ([0-9]+)\/RNTI [[:xdigit:]]+ complete!.*/move \1/p
' "$CU_LOG" | while read -r event id value; do
    case "$event" in
    reset)
        connected=() assoc=() cells=() serving=() target=()
        known=false uncertain=false
        ;;
    assoc) assoc[$id]=$value ;;
    cell) cells[$id]=$value ;;
    up)
        connected[$id]=1
        known=true
        ;;
    down)
        du=${assoc[$id]}
        if [[ -z $du ]]; then
            uncertain=true
            continue
        fi
        unset 'connected[$du]' 'assoc[$id]'
        for ue in "${!serving[@]}"; do
            if [[ ${serving[$ue]} == "$du" ]]; then unset 'serving[$ue]'; fi
        done
        for cell in "${!cells[@]}"; do
            if [[ ${cells[$cell]} == "$du" ]]; then unset 'cells[$cell]'; fi
        done
        ;;
    release) unset 'serving[$id]' 'target[$id]' ;;
    SetupComplete | ReestablishmentComplete)
        # RRC prints the cell ID in hex; F1 setup prints it in decimal.
        serving[$id]=${cells[$((16#$value))]:-unknown}
        ;;
    prepare) unset 'target[$id]' ;;
    ReconfigurationComplete) target[$id]=${cells[$((16#$value))]:-unknown} ;;
    move)
        serving[$id]=${target[$id]:-unknown}
        unset 'target[$id]'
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

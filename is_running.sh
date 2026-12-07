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

SCRIPT_DIR=$(dirname "$(realpath "$0")")
cd "$SCRIPT_DIR"

PROCESS_SNAPSHOT=$(ps -eo args=)

SRSRAN_UE_NUMBERS=$(printf '%s\n' "$PROCESS_SNAPSHOT" | grep 'srsue --config_file' | sed -n 's/.*ip netns exec \(ue[0-9][0-9]*\).*/\1/p' | sort -Vu | paste -sd ' ' -)
if [ -n "$SRSRAN_UE_NUMBERS" ]; then
    echo "User Equipment (srsRAN_4G): RUNNING ($SRSRAN_UE_NUMBERS)"
elif printf '%s\n' "$PROCESS_SNAPSHOT" | grep -Eq '(^|/)srsue([[:space:]]|$)'; then
    echo "User Equipment (srsRAN_4G): RUNNING"
else
    echo "User Equipment (srsRAN_4G): NOT_RUNNING"
fi

DURANTA_UE_NUMBERS=$(printf '%s\n' "$PROCESS_SNAPSHOT" | grep 'nr-uesoftmodem' | sed -n 's/.*ip netns exec \(ue[0-9][0-9]*\).*/\1/p' | sort -Vu | paste -sd ' ' -)
if [ -n "$DURANTA_UE_NUMBERS" ]; then
    echo "User Equipment (Duranta): RUNNING ($DURANTA_UE_NUMBERS)"
elif printf '%s\n' "$PROCESS_SNAPSHOT" | grep -Eq '(^|/)nr-uesoftmodem([[:space:]]|$)'; then
    echo "User Equipment (Duranta): RUNNING"
else
    echo "User Equipment (Duranta): NOT_RUNNING"
fi

echo
OCUDU_STATUS=$(GNB_STATUS_ONLY=true "$SCRIPT_DIR/Next_Generation_Node_B/is_running.sh" 2>/dev/null | grep '^gNodeB:' | tail -n 1)
OCUDU_STATUS=${OCUDU_STATUS#gNodeB: }
echo "gNodeB (OCUDU): ${OCUDU_STATUS:-NOT_RUNNING}"

DURANTA_STATUS=$("$SCRIPT_DIR/OpenAirInterface_Testbed/Next_Generation_Node_B/is_running.sh" 2>/dev/null | grep '^gNodeB:' | tail -n 1)
DURANTA_STATUS=${DURANTA_STATUS#gNodeB: }
echo "gNodeB (Duranta): ${DURANTA_STATUS:-NOT_RUNNING}"

echo
if command -v kubectl >/dev/null 2>&1 &&
    kubectl get pods -n ricplt --request-timeout=2s --no-headers 2>/dev/null | grep -Eq 'e2term.*[[:space:]]Running([[:space:]]|$)'; then
    echo "Near-RT RIC (O-RAN SC): RUNNING"
else
    echo "Near-RT RIC (O-RAN SC): NOT_RUNNING"
fi

if printf '%s\n' "$PROCESS_SNAPSHOT" | grep -Eq '(^|/)nearRT-RIC([[:space:]]|$)'; then
    echo "Near-RT RIC (FlexRIC): RUNNING"
else
    echo "Near-RT RIC (FlexRIC): NOT_RUNNING"
fi

echo
CORE_STATUS=$("$SCRIPT_DIR/5G_Core_Network/is_running.sh" 2>/dev/null)
echo "${CORE_STATUS:-5G Core: NOT_RUNNING}"

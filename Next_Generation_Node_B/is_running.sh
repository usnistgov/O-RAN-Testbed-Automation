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

APTVARS="NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive"
if ! command -v realpath &>/dev/null; then
    echo "Package \"coreutils\" not found, installing..."
    sudo env $APTVARS apt-get install -y coreutils
fi

SCRIPT_DIR=$(dirname "$(realpath "$0")")
cd "$SCRIPT_DIR"

USE_ZMQ_CHANNEL_EMULATOR=true

if [ -n "$(./install_scripts/get_zmq_channel_emulator_config.sh --pids)" ]; then
    echo "ZeroMQ Channel Emulator: RUNNING"
elif [ "$USE_ZMQ_CHANNEL_EMULATOR" = "true" ]; then
    echo "ZeroMQ Channel Emulator: NOT_RUNNING"
fi

RUNNING_GNB_COMPONENTS=()
if pgrep -x "gnb" >/dev/null; then
    RUNNING_GNB_COMPONENTS+=("gnb")
fi
if pgrep -x "ocu" >/dev/null; then
    RUNNING_GNB_COMPONENTS+=("cu")
fi
while read -r PROCESS_LINE; do
    DU_NUMBER=$(echo "$PROCESS_LINE" | sed -n 's|.*configs/split_du\([0-9][0-9]*\)\.yaml.*|\1|p')
    if [ -n "$DU_NUMBER" ] && [[ ! " ${RUNNING_GNB_COMPONENTS[*]} " =~ " du$DU_NUMBER " ]]; then
        RUNNING_GNB_COMPONENTS+=("du$DU_NUMBER")
    fi
done < <(pgrep -af "[o]du.*configs/split_du" || true)

if [ "${#RUNNING_GNB_COMPONENTS[@]}" -gt 0 ]; then
    echo "gNodeB: RUNNING (${RUNNING_GNB_COMPONENTS[*]})"
elif pgrep -x "odu" >/dev/null; then
    echo "gNodeB: RUNNING"
else
    echo "gNodeB: NOT_RUNNING"
fi

if [ "${GNB_STATUS_ONLY:-false}" = "true" ]; then
    exit 0
fi

if command -v docker &>/dev/null; then
    # Check if the grafana container is running
    if docker ps --format '{{.Names}}' 2>/dev/null | grep -Eq "^ocudu-grafana$"; then
        echo "Grafana: RUNNING"
    fi
    # Check if the netconf container is running
    if docker ps --format '{{.Names}}' 2>/dev/null | grep -Eq "^ocudu_netconf$"; then
        echo "Netconf: RUNNING"
    fi
fi

if pgrep -f "^$SCRIPT_DIR/ocudu_o1_adapter/venv/bin/python3 src/o1_adapter[.]py " >/dev/null; then
    echo "O1_Adapter: RUNNING"
fi

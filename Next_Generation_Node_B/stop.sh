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

SELECTOR=""
if [ "$#" -gt 1 ]; then
    echo "Usage: $0 [gnb|cu|du<number>|<number>]"
    exit 1
elif [ "$#" -eq 1 ]; then
    SELECTOR="$1"
fi

DU_NUMBER=""
if [[ "$SELECTOR" =~ ^[1-9][0-9]*$ ]]; then
    DU_NUMBER="$SELECTOR"
    SELECTOR="du$DU_NUMBER"
elif [[ "$SELECTOR" =~ ^du[1-9][0-9]*$ ]]; then
    DU_NUMBER="${SELECTOR:2}"
elif [ -n "$SELECTOR" ] && [ "$SELECTOR" != "gnb" ] && [ "$SELECTOR" != "cu" ]; then
    echo "Usage: $0 [gnb|cu|du<number>|<number>]"
    exit 1
fi

if [ -z "$SELECTOR" ] && command -v docker &>/dev/null; then
    if docker ps --format '{{.Names}}' 2>/dev/null | grep -Eq "^ocudu-grafana$" || sudo docker ps --format '{{.Names}}' 2>/dev/null | grep -Eq "^ocudu-grafana$"; then
        ./stop_grafana_webui.sh
    fi
fi

STOP_O1_ADAPTER=false
if [[ -z "$SELECTOR" ]]; then
    if pgrep -f "[s]rc/o1_adapter" >/dev/null; then
        STOP_O1_ADAPTER=true
    elif command -v docker &>/dev/null; then
        if docker ps --format '{{.Names}}' 2>/dev/null | grep -Eq '^ocudu_netconf$' || sudo docker ps --format '{{.Names}}' 2>/dev/null | grep -Eq '^ocudu_netconf$'; then
            STOP_O1_ADAPTER=true
        fi
    fi
fi
if $STOP_O1_ADAPTER; then
    echo "Stopping O1 Adapter..."
    ./additional_scripts/stop_o1_adapter.sh
fi

if [ -z "$SELECTOR" ]; then
    sudo pkill -x gnb >/dev/null 2>&1
    sudo pkill -x ocu >/dev/null 2>&1
    sudo pkill -x odu >/dev/null 2>&1
    if [ "$USE_ZMQ_CHANNEL_EMULATOR" = "true" ]; then
        sudo ./install_scripts/stop_zmq_channel_emulator.sh
    fi
elif [ "$SELECTOR" = "gnb" ]; then
    sudo pkill -x gnb >/dev/null 2>&1
elif [ "$SELECTOR" = "cu" ]; then
    sudo pkill -x ocu >/dev/null 2>&1
else
    sudo pkill -f "[o]du.*configs/split_du${DU_NUMBER}\.yaml" >/dev/null 2>&1
fi

COUNT=0
MAX_COUNT=5
sleep 1
while [ "$COUNT" -lt "$MAX_COUNT" ]; do
    IS_RUNNING=$(./is_running.sh)
    STOPPED=false
    if [ -z "$SELECTOR" ]; then
        if echo "$IS_RUNNING" | grep -q "gNodeB: NOT_RUNNING" && { [ "$USE_ZMQ_CHANNEL_EMULATOR" != "true" ] || echo "$IS_RUNNING" | grep -q "ZeroMQ Channel Emulator: NOT_RUNNING"; }; then
            STOPPED=true
        fi
    elif ! echo "$IS_RUNNING" | grep -Eq "(^|[ (])${SELECTOR}([ )]|$)"; then
        STOPPED=true
    fi

    if [ "$STOPPED" = "true" ]; then
        break
    fi
    COUNT=$((COUNT + 1))
    echo "$IS_RUNNING [$((MAX_COUNT - COUNT + 1))]"
    sleep 2
done

if [ "$STOPPED" != "true" ]; then
    if [ -z "$SELECTOR" ]; then
        echo "The gNodeB did not stop in time, sending forceful kill signal..."
        sudo pkill -9 -x gnb >/dev/null 2>&1
        sudo pkill -9 -x ocu >/dev/null 2>&1
        sudo pkill -9 -x odu >/dev/null 2>&1
    elif [ "$SELECTOR" = "gnb" ]; then
        sudo pkill -9 -x gnb >/dev/null 2>&1
    elif [ "$SELECTOR" = "cu" ]; then
        sudo pkill -9 -x ocu >/dev/null 2>&1
    else
        sudo pkill -9 -f "[o]du.*configs/split_du${DU_NUMBER}\.yaml" >/dev/null 2>&1
    fi
fi

stty sane || true
./is_running.sh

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

APTVARS="NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive"
if ! command -v realpath &>/dev/null; then
    echo "Package \"coreutils\" not found, installing..."
    sudo env $APTVARS apt-get install -y coreutils
fi

SCRIPT_DIR=$(dirname "$(realpath "$0")")

DU_NUMBER="$1"
if [ -z "$DU_NUMBER" ]; then
    echo "ERROR: A DU number must be provided as an argument."
    echo "    For example, $0 1"
    exit 1
fi
if ! [[ "$DU_NUMBER" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERROR: DU number must be a positive integer."
    exit 1
fi

cd "$SCRIPT_DIR"

if ./is_running.sh | grep -Eq "(^|[ (])du${DU_NUMBER}([ )]|$)"; then
    echo "Already running gNodeB (DU $DU_NUMBER)."
else
    if [ ! -f "configs/split_du${DU_NUMBER}.yaml" ]; then
        echo "Configuration for DU $DU_NUMBER does not exist. Please run ./generate_configurations.sh first."
        exit 1
    fi

    ./install_scripts/run_zmq_channel_emulator.sh
    if ! ./is_cu_ready.sh | grep -qx true; then
        ./run_background_split_cu.sh
    fi

    echo "Starting DU $DU_NUMBER in background..."
    sudo -v
    sudo setsid --wait bash -c "exec stdbuf -oL -eL \"$SCRIPT_DIR/run_split_du.sh\" $DU_NUMBER" </dev/null >/dev/null 2>&1 &
    DU_PID=$!
    stty sane || true

    ATTEMPT=0
    while ! ./is_du_ready.sh "$DU_NUMBER" | grep -qx true; do
        sleep 0.5
        ATTEMPT=$((ATTEMPT + 1))
        if ! ps -p "$DU_PID" >/dev/null; then
            wait "$DU_PID" 2>/dev/null || true
            echo "DU $DU_NUMBER exited before it was ready. Recent log:"
            tail -n 80 "logs/split_du${DU_NUMBER}_stdout.txt" 2>/dev/null || true
            ./stop.sh "$DU_NUMBER"
            exit 1
        fi
        if [ "$ATTEMPT" -ge 120 ]; then
            echo "DU $DU_NUMBER did not become ready after 60 seconds. Recent log:"
            tail -n 120 "logs/split_du${DU_NUMBER}_stdout.txt" 2>/dev/null || true
            ./stop.sh "$DU_NUMBER"
            exit 1
        fi
    done

    stty sane || true
    ./is_running.sh
fi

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

USE_ZMQ_CHANNEL_EMULATOR=false

if [ -n "$(./install_scripts/get_zmq_channel_emulator_config.sh --pids)" ]; then
    echo "ZeroMQ Channel Emulator: RUNNING"
elif [ "$USE_ZMQ_CHANNEL_EMULATOR" = "true" ]; then
    echo "ZeroMQ Channel Emulator: NOT_RUNNING"
fi

RUNNING_CUDU_NUMBERS=()
# check for cu.conf from the configuration file path
while read -r LINE; do
    CU_DU=$(echo "$LINE" | grep -oP "configs/split_cu\.conf" | sed 's/.conf//')
    if [[ -n $CU_DU ]]; then
        # Add to array only if not already present
        if [[ ! " ${RUNNING_CUDU_NUMBERS[@]} " =~ " cu " ]]; then
            RUNNING_CUDU_NUMBERS+=("cu")
        fi
    fi
done < <(pgrep -af "nr-softmodem -O " | grep "configs/split_cu")

# Attempt to extract the DU number from the configuration file path
while read -r LINE; do
    DU_NUMBER=$(echo "$LINE" | grep -oP "configs/split_du\K\d+\.conf" | sed 's/.conf//')
    if [[ -n $DU_NUMBER ]]; then
        # Add to array only if not already present
        if [[ ! " ${RUNNING_CUDU_NUMBERS[@]} " =~ " du$DU_NUMBER " ]]; then
            RUNNING_CUDU_NUMBERS+=("du$DU_NUMBER")
        fi
    fi
done < <(pgrep -af "nr-softmodem -O " | grep "configs/split_du")

# If any CU or DU found, also check for gnb.conf from the configuration file path
if [ ${#RUNNING_CUDU_NUMBERS[@]} -gt 0 ]; then
    while read -r LINE; do
        GNB=$(echo "$LINE" | grep -oP "configs/gnb\.conf" | sed 's/.conf//')
        if [[ -n $GNB ]]; then
            # Add to array only if not already present
            if [[ ! " ${RUNNING_CUDU_NUMBERS[@]} " =~ " gnb " ]]; then
                RUNNING_CUDU_NUMBERS+=("gnb")
            fi
        fi
    done < <(pgrep -af "nr-softmodem -O " | grep "configs/gnb")
fi

# Check if the DU is running
if [ ${#RUNNING_CUDU_NUMBERS[@]} -gt 0 ]; then
    echo "gNodeB: RUNNING (${RUNNING_CUDU_NUMBERS[*]})"
else
    if pgrep -x "nr-softmodem" >/dev/null; then
        echo "gNodeB: RUNNING"
    else
        echo "gNodeB: NOT_RUNNING"
    fi
fi

if command -v docker >/dev/null && docker ps --format '{{.Names}} {{.Image}}' | grep -Eq '^adapter-gnb adapter-gnb(:latest)?$'; then
    echo "O1_Adapter: RUNNING"
fi

# if pgrep -x "nr-softmodem" >/dev/null; then
#     echo "gNodeB: RUNNING"
# else
#     echo "gNodeB: NOT_RUNNING"
# fi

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

if [ "$#" -ne 0 ]; then
    echo "Usage: $0"
    exit 1
fi

# Keep the path used by the calling component
SCRIPT_DIR="$(cd "$(dirname "$0")" >/dev/null 2>&1 && pwd)"
GET_CONFIG="$SCRIPT_DIR/get_zmq_channel_emulator_config.sh"
PID=$("$GET_CONFIG" --pids)

if [ -z "$PID" ]; then
    echo "ZeroMQ Channel Emulator is not running."
    exit 0
fi
if [[ "$PID" == *$'\n'* ]]; then
    echo "ERROR: More than one process matches this ZeroMQ Channel Emulator." >&2
    exit 1
fi

wait_for_stop() {
    local ATTEMPT
    for ((ATTEMPT = 0; ATTEMPT < $1; ATTEMPT++)); do
        if ! "$GET_CONFIG" --pids | grep -Fxq "$PID"; then
            return 0
        fi
        sleep 1
    done
    ! "$GET_CONFIG" --pids | grep -Fxq "$PID"
}

echo "Stopping ZeroMQ Channel Emulator..."
kill -TERM "$PID"
if ! wait_for_stop 11; then
    echo "The emulator did not stop in time, sending a forceful kill signal..."
    if "$GET_CONFIG" --pids | grep -Fxq "$PID"; then
        kill -KILL "$PID"
    fi
    if ! wait_for_stop 2; then
        echo "ERROR: Could not stop the ZeroMQ Channel Emulator." >&2
        exit 1
    fi
fi
echo "ZeroMQ Channel Emulator stopped."

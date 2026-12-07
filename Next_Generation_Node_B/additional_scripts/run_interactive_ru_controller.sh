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
PARENT_DIR=$(dirname "$SCRIPT_DIR")
ADAPTER_DIR="$PARENT_DIR/ocudu_o1_adapter"
PYTHON="$ADAPTER_DIR/venv/bin/python3"

if [ "$#" -ne 0 ]; then
    echo "Usage: $0" >&2
    exit 1
fi
if [ ! -x "$PYTHON" ] || [ ! -f "$ADAPTER_DIR/src/ru_controller.py" ]; then
    echo "ERROR: Please install the OCUDU O1 adapter first." >&2
    exit 1
fi

echo "OCUDU O-RU Management (Open Fronthaul M-plane)"
echo "WARNING: SSH host key verification is disabled. Please use a trusted management network."
read -r -p "O-RU IP address or hostname: " RU_HOST || exit 1
read -r -p "NETCONF port [830]: " RU_PORT || exit 1
RU_PORT=${RU_PORT:-830}
if [[ -z "$RU_HOST" || ! "$RU_PORT" =~ ^[0-9]{1,5}$ ]] || ((10#$RU_PORT < 1 || 10#$RU_PORT > 65535)); then
    echo "ERROR: Please enter an O-RU host and a port from 1 to 65535." >&2
    exit 1
fi
read -r -p "O-RU username: " RU_USERNAME || exit 1
unset RU_PASSWORD
IFS= read -r -s -p "O-RU password: " RU_PASSWORD || exit 1
echo
if [ -z "$RU_USERNAME" ] || [ -z "$RU_PASSWORD" ]; then
    echo "ERROR: Please supply the O-RU username and password." >&2
    exit 1
fi

cd "$ADAPTER_DIR/src"
while true; do
    echo
    echo "OCUDU O-RU Management"
    echo "1: Get O-RU configuration"
    echo "2: Get active alarms"
    echo "3: Enable performance measurements"
    echo "4: Monitor performance measurements and maintain supervision"
    echo "5: Configure the fronthaul interface"
    echo "6: Activate or deactivate carriers"
    echo "7: Exit"
    read -r -p "Selection: " SELECTION || exit 0
    CONFIRM=""
    case "$SELECTION" in
    1)
        ARGS=(--get_config)
        ;;
    2)
        ARGS=(--get_alarms)
        ;;
    3)
        read -r -p "Measurement interval in seconds [60]: " INTERVAL || exit 0
        INTERVAL=${INTERVAL:-60}
        if [[ ! "$INTERVAL" =~ ^[1-9][0-9]*$ ]]; then
            echo "ERROR: Please enter a positive measurement interval." >&2
            continue
        fi
        ARGS=(--set_pm --pm-interval "$INTERVAL")
        CONFIRM="Enable measurements every $INTERVAL seconds"
        ;;
    4)
        ARGS=(--get_pm)
        CONFIRM="Monitor performance measurements and maintain O-RU supervision"
        ;;
    5)
        read -r -p "O-RU MAC address: " RU_MAC || exit 0
        read -r -p "Fronthaul VLAN: " VLAN || exit 0
        if [[ ! "$RU_MAC" =~ ^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$ || ! "$VLAN" =~ ^[0-9]{1,4}$ ]] || ((10#$VLAN < 1 || 10#$VLAN > 4094)); then
            echo "ERROR: Please enter a MAC address and a VLAN from 1 to 4094." >&2
            continue
        fi
        ARGS=(--set_interface --ru_mac_addr "$RU_MAC" --vlan "$VLAN")
        CONFIRM="Configure the fronthaul interface with MAC $RU_MAC and VLAN $VLAN"
        ;;
    6)
        read -r -p "Carrier state (ACTIVE/INACTIVE): " STATE || exit 0
        case "${STATE^^}" in
        ACTIVE) CONFIRM="Activate carriers (may start RF transmission)" ;;
        INACTIVE) CONFIRM="Deactivate carriers (may interrupt service)" ;;
        *)
            echo "ERROR: Please enter ACTIVE or INACTIVE." >&2
            continue
            ;;
        esac
        ARGS=(--activate_carriers --carrier_state "${STATE^^}")
        ;;
    7) exit 0 ;;
    *)
        echo "ERROR: Please select 1 through 7." >&2
        continue
        ;;
    esac

    if [ -n "$CONFIRM" ]; then
        read -r -p "$CONFIRM on $RU_HOST:$RU_PORT? [y/N] " ANSWER || exit 0
        case "${ANSWER,,}" in y | yes) ;; *) continue ;; esac
    fi

    # Keep out of process list since password is passed as argument
    if ! "$PYTHON" -c 'import runpy, sys
sys.argv.append("--password=" + open(3).readline().rstrip("\n"))
runpy.run_module("ru_controller", run_name="__main__", alter_sys=True)' --host "$RU_HOST" --port "$RU_PORT" --username "$RU_USERNAME" "${ARGS[@]}" 3<<<"$RU_PASSWORD"; then
        echo "ERROR: The O-RU operation did not complete." >&2
    fi
done

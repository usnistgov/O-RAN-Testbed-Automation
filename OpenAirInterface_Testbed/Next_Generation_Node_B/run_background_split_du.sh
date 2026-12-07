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

# Parse arguments
RFSIM_SERVER=1
IMSCOPE_ENABLED=false
EXTERNAL_CU=false
while [[ $# -gt 0 ]]; do
    case "$1" in
    [0-9]*)
        DU_NUMBER="$1"
        shift
        ;;
    --no-rfsim-server)
        RFSIM_SERVER=0
        shift
        ;;
    --imscope)
        IMSCOPE_ENABLED=true
        shift
        ;;
    --external-cu)
        EXTERNAL_CU=true
        shift
        ;;
    *)
        echo "ERROR: Unknown argument: $1"
        exit 1
        ;;
    esac
done
if [ -z "$DU_NUMBER" ]; then
    echo "ERROR: A DU number must be provided as an argument."
    echo "    For example, $0 1 [--no-rfsim-server] [--imscope] [--external-cu]"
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
    if [ ! -d "configs" ]; then
        echo "Configuration directory does not exist. Please run ./generate_configurations.sh first."
        exit 1
    fi

    echo "Starting DU $DU_NUMBER in background..."

    RFSIM_SERVER_ARG=""
    if [ "$RFSIM_SERVER" -eq 0 ]; then
        RFSIM_SERVER_ARG="--no-rfsim-server"
    fi
    EXTERNAL_CU_ARG=""
    if [ "$EXTERNAL_CU" = "true" ]; then
        EXTERNAL_CU_ARG=" --external-cu"
    fi
    sudo -v # Ensure sudo session is active
    if [ "$IMSCOPE_ENABLED" = "true" ]; then
        if [ "$EXTERNAL_CU" = "false" ] && ! "$SCRIPT_DIR/is_cu_ready.sh" | grep -qx true; then
            "$SCRIPT_DIR/run_background_split_cu.sh"
        fi
        sudo "$SCRIPT_DIR/install_scripts/setup_du_namespace.sh" "$DU_NUMBER"
        if [ -f "$SCRIPT_DIR/logs/split_du${DU_NUMBER}_stdout.txt" ]; then
            sudo chown "${SUDO_USER:-$USER}" "$SCRIPT_DIR/logs/split_du${DU_NUMBER}_stdout.txt"
        fi
        sudo --preserve-env=DISPLAY,XAUTHORITY,WAYLAND_DISPLAY,XDG_RUNTIME_DIR setsid --wait bash -c "exec stdbuf -oL -eL \"$SCRIPT_DIR/run_split_du.sh\" $DU_NUMBER $RFSIM_SERVER_ARG$EXTERNAL_CU_ARG --imscope" </dev/null >/dev/null 2>&1 &
    else
        sudo setsid --wait bash -c "exec stdbuf -oL -eL \"$SCRIPT_DIR/run_split_du.sh\" $DU_NUMBER $RFSIM_SERVER_ARG$EXTERNAL_CU_ARG" </dev/null >/dev/null 2>&1 &
    fi
    DU_PID=$!
    stty sane || true

    ATTEMPT=0
    while ! ./is_running.sh | grep -Eq "(^|[ (])du${DU_NUMBER}([ )]|$)"; do
        stty sane || true
        sleep 0.5
        if ! ps -p "$DU_PID" >/dev/null; then
            wait "$DU_PID" || true
            echo "DU $DU_NUMBER exited before it started. Check logs/split_du${DU_NUMBER}_stdout.txt."
            exit 1
        fi
        ATTEMPT=$((ATTEMPT + 1))
        if [ $ATTEMPT -ge 120 ]; then
            echo "DU $DU_NUMBER did not start after 60 seconds. Check logs/split_du${DU_NUMBER}_stdout.txt."
            exit 1
        fi
    done

    stty sane || true
    ./is_running.sh
fi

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
PARENT_DIR=$(dirname "$SCRIPT_DIR")

FLEXRIC_LIBRARY_DIR="flexric/build/flexric_libraries/lib/flexric/"
if [[ "$FLEXRIC_LIBRARY_DIR" != /* ]]; then
    FULL_SM_DIR="$PARENT_DIR/$FLEXRIC_LIBRARY_DIR"
else
    FULL_SM_DIR="$FLEXRIC_LIBRARY_DIR"
fi
if [[ "$FULL_SM_DIR" != */ ]]; then
    FULL_SM_DIR="${FULL_SM_DIR}/"
fi

cd "$PARENT_DIR/flexric/"

if pgrep -f '[x]app_handover_trigger( |$)' >/dev/null; then
    echo "ERROR: xApp handover trigger is already running."
    exit 1
fi

CONFIG_ARGS=()
if [ -f "../configs/flexric.conf" ]; then
    CONFIG_ARGS=(-c ../configs/flexric.conf)
fi

XAPP_PATH="./build/examples/xApp/c/handover/xapp_handover_trigger"
if [ ! -x "$XAPP_PATH" ]; then
    echo "ERROR: Handover xApp was not found. Please run ./full_install.sh first."
    exit 1
fi

echo "Starting xApp handover trigger..."
exec "$XAPP_PATH" "${CONFIG_ARGS[@]}" -p "$FULL_SM_DIR"

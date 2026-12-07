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

CORE_TO_USE=$(yq eval '.core_to_use // ""' options.yaml 2>/dev/null)
if [[ "$CORE_TO_USE" == "null" || -z "$CORE_TO_USE" ]]; then
    CORE_TO_USE="open5gs"
fi
if [[ "$CORE_TO_USE" != "open5gs" ]]; then
    exec "$SCRIPT_DIR/Additional_Cores_5GDeploy/is_running.sh"
fi

PROCESS_NAMES=$(ps -eo comm=)
PROCESS_ARGUMENTS=$(ps -eo args=)
CORE_COMPONENTS=()
for COMPONENT in mme sgwc smf amf sgwu upf hss pcrf nrf scp ausf udm pcf nssf bsf udr; do
    if printf '%s\n' "$PROCESS_NAMES" | grep -qx "open5gs-${COMPONENT}d"; then
        CORE_COMPONENTS+=("$COMPONENT")
    fi
done

if printf '%s\n' "$PROCESS_NAMES" | grep -qx "open5gs-seppd"; then
    CORE_COMPONENTS+=("sepp")
fi
if printf '%s\n' "$PROCESS_ARGUMENTS" | grep -Eq 'open5gs-webui|open5gs/webui/server/index.js|node server/index.js'; then
    CORE_COMPONENTS+=("webui")
fi

if [ ${#CORE_COMPONENTS[@]} -gt 0 ]; then
    echo "5G Core (Open5GS): RUNNING (${CORE_COMPONENTS[*]})"
else
    echo "5G Core (Open5GS): NOT_RUNNING"
fi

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

echo "# Script: $(realpath "$0") $@"

SCRIPT_DIR=$(dirname "$(realpath "$0")")
cd "$(dirname "$SCRIPT_DIR")"

# Get the file path from the command line argument
RECIPE_PATH=$1

# Check if the file path is provided
if [[ -z "$RECIPE_PATH" ]]; then
    echo "ERROR: No file path provided."
    echo "Usage: $0 <path_to_yaml_file>"
    exit 1
fi

# Check if the file exists and is readable
if [[ ! -f "$RECIPE_PATH" ]]; then
    echo "ERROR: File '$RECIPE_PATH' does not exist."
    exit 1
fi

if [[ ! -r "$RECIPE_PATH" ]]; then
    echo "ERROR: File '$RECIPE_PATH' is not readable."
    exit 1
fi

# Ensure the correct YAML editor is installed
sudo ./install_scripts/ensure_consistent_yq.sh

# Function to update YAML configuration files
update_yaml() {
    local FILE_PATH=$1
    local PROPERTY=$2
    local VALUE=$3
    echo "Updating $FILE_PATH: setting $PROPERTY to $VALUE"
    if [[ "$VALUE" == "true" || "$VALUE" == "false" ]]; then
        yq e "$PROPERTY = $VALUE" -i $FILE_PATH
    else
        yq e "$PROPERTY = \"$VALUE\"" -i $FILE_PATH
    fi
}

# Guide from the Non-RT RIC wiki:
# https://lf-o-ran-sc.atlassian.net/wiki/spaces/RICNR/pages/929792370/Release+N+-+Run+in+Kubernetes

update_yaml $RECIPE_PATH '.nonrtric.installPms' 'true'
update_yaml $RECIPE_PATH '.nonrtric.installA1controller' 'false'
update_yaml $RECIPE_PATH '.nonrtric.installA1simulator' 'true'
update_yaml $RECIPE_PATH '.nonrtric.installControlpanel' 'true'
update_yaml $RECIPE_PATH '.nonrtric.installInformationservice' 'true'
update_yaml $RECIPE_PATH '.nonrtric.installNonrtricgateway' 'true'
update_yaml $RECIPE_PATH '.nonrtric.installKong' 'true'
update_yaml $RECIPE_PATH '.nonrtric.installTopology' 'true'
update_yaml $RECIPE_PATH '.nonrtric.installDmaapadapterservice' 'true'
update_yaml $RECIPE_PATH '.nonrtric.installDmeparticipant' 'true'
update_yaml $RECIPE_PATH '.nonrtric.installrAppmanager' 'true'
update_yaml $RECIPE_PATH '.nonrtric.installCapifcore' 'true'
update_yaml $RECIPE_PATH '.nonrtric.installServicemanager' 'true'
update_yaml $RECIPE_PATH '.nonrtric.installRanpm' 'true'

# Authorize local ChartMuseum repository for rApp deployment
ONAP_RECIPE_PATH="$(dirname "$RECIPE_PATH")/onap-override.yaml"
INTERFACE=$(ip -4 route show default | awk 'NR == 1 {print $5}')
HOST_IP=$(ip -o -4 addr show dev "$INTERFACE" scope global | awk 'NR == 1 {split($4, ADDRESS, "/"); print ADDRESS[1]}')
if [ -z "$HOST_IP" ]; then
    echo "ERROR: No IPv4 address on the default network interface." >&2
    exit 1
fi
CHART_REPO_URL="http://$HOST_IP:18080" yq e '
    .policy."policy-clamp-ac-k8s-ppnt".repoList.helm.repos |=
        (map(select(.repoName != "local")) + [{"repoName": "local", "address": strenv(CHART_REPO_URL)}])
' -i "$ONAP_RECIPE_PATH" || exit 1

# Allow for the 120-second participant heartbeat
yq e '.policy."policy-clamp-runtime-acm".customTimeout.maxStatusWaitMs = 180000' -i "$ONAP_RECIPE_PATH" || exit 1

# Use Silo (https://github.com/pgsty/silo) for MinIO
update_yaml $RECIPE_PATH '.common.minio.nexusProxyRepo' 'docker.io'
update_yaml $RECIPE_PATH '.common.minio.image.minio.name' 'pgsty/silo'
update_yaml $RECIPE_PATH '.common.minio.image.minio.tag' 'RELEASE.2026-11-12T00-00-00Z@sha256:c20d112390b9a9ce8c11b8af95ad35bcaa62f4759663c09c936cd8d2b511f329'
update_yaml $RECIPE_PATH '.common.minio.image.minioclient.name' 'pgsty/mc'
update_yaml $RECIPE_PATH '.common.minio.image.minioclient.tag' 'RELEASE.2026-11-12T00-00-00Z@sha256:b532278b7a3747dbab6fe45eebb40a653efa704e6758e24e9d9ec54fc96c1800'

# Add Rics configuration to policymanagementservice
echo "Updating $RECIPE_PATH: configuring rics"
yq e '.policymanagementservice.application.app.filepath = "/var/policy-management-service/application_configuration.json"' -i "$RECIPE_PATH"
yq e '.policymanagementservice.config.config.controller = []' -i "$RECIPE_PATH"
yq e '.policymanagementservice.config.config.ric = [
  {"name": "ric1", "baseUrl": "http://a1-sim-osc-0.nonrtric:8085", "managedElementIds": ["kista_1", "kista_2"]},
  {"name": "ric2", "baseUrl": "http://a1-sim-osc-1.nonrtric:8085", "managedElementIds": ["kista_1", "kista_2"]},
  {"name": "ric3", "baseUrl": "http://a1-sim-std-0.nonrtric:8085", "managedElementIds": ["kista_1", "kista_2"]},
  {"name": "ric4", "baseUrl": "http://a1-sim-std-1.nonrtric:8085", "managedElementIds": ["kista_1", "kista_2"]},
  {"name": "ric5", "baseUrl": "http://a1-sim-std2-0.nonrtric:8085", "managedElementIds": ["kista_1", "kista_2"]},
  {"name": "ric6", "baseUrl": "http://a1-sim-std2-1.nonrtric:8085", "managedElementIds": ["kista_1", "kista_2"]}
]' -i "$RECIPE_PATH"

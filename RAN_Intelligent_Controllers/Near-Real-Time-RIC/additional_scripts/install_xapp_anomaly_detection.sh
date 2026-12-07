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

# Run this script to build and deploy the Anamoly Detection xApp (ad) in the Near-Real-Time RIC.
# More information can be found at: https://github.com/o-ran-sc/ric-app-ad and https://docs.o-ran-sc.org/projects/o-ran-sc-ric-app-ad/en/latest/overview.html

# Exit immediately if a command fails
set -e

CURRENT_DIR=$(pwd)
SCRIPT_DIR=$(dirname "$(realpath "$0")")
PARENT_DIR=$(dirname "$SCRIPT_DIR")
cd "$PARENT_DIR"

if ! kubectl get pods -n ricplt | grep r4-influxdb-influxdb2 &>/dev/null; then
    echo "The InfluxDB pod is not running, installing it..."
    ./install_scripts/install_influxdb_pod.sh
fi

if [ "$CHART_REPO_URL" != "http://0.0.0.0:8090" ]; then
    echo "Registering the Chart Museum URL..."
    ./install_scripts/register_chart_museum_url.sh
    export CHART_REPO_URL="http://0.0.0.0:8090"
fi
sudo ./install_scripts/run_chart_museum.sh

mkdir -p xApps
cd xApps

if [ ! -d "ad" ]; then
    echo "Cloning Anamoly Detection xApp (ad)..."
    ./../install_scripts/git_clone.sh https://gerrit.o-ran-sc.org/r/ric-app/ad.git --https
fi

cd ad

################################################################################
# Patching the Anamoly Detection xApp (ad) to enable its functionality         #
################################################################################

INFLUXDB_TOKEN_PATH="$PARENT_DIR/influxdb_auth_token.json"
if [ ! -f "$INFLUXDB_TOKEN_PATH" ]; then
    echo "Creating an InfluxDB token to influxdb_auth_token.json..."
    kubectl exec -it r4-influxdb-influxdb2-0 --namespace ricplt -- influx auth create --org influxdata --all-access --json >"$INFLUXDB_TOKEN_PATH"
fi
INFLUXDB_TOKEN=$(jq -r '.token' "$INFLUXDB_TOKEN_PATH")

if ! git apply --reverse --check "$PARENT_DIR/install_patch_files/xApps/ad/Dockerfile.patch" 2>/dev/null; then
    git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/xApps/ad/Dockerfile.patch"
fi

if ! git apply --reverse --check "$PARENT_DIR/install_patch_files/xApps/ad/src/ad_train.py.patch" 2>/dev/null; then
    git apply --verbose "$PARENT_DIR/install_patch_files/xApps/ad/src/ad_train.py.patch"
fi

if ! git apply --reverse --check "$PARENT_DIR/install_patch_files/xApps/ad/src/ad_model.py.patch" 2>/dev/null; then
    git apply --verbose "$PARENT_DIR/install_patch_files/xApps/ad/src/ad_model.py.patch"
fi

git restore src/ad_config.ini
if [ ! -f "src/ad_config.previous.ini" ]; then
    echo "Patching src/ad_config.ini..."
    cp src/ad_config.ini src/ad_config.previous.ini
    cp src/ad_config.previous.ini "$PARENT_DIR/install_patch_files/xApps/ad/src/ad_config.previous.ini"
fi
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/xApps/ad/src/ad_config.ini.patch"

git restore src/database.py
if [ ! -f "src/database.previous.py" ]; then
    echo "Patching src/database.py..."
    cp src/database.py src/database.previous.py
    cp src/database.previous.py "$PARENT_DIR/install_patch_files/xApps/ad/src/database.previous.py"
fi
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/xApps/ad/src/database.py.patch"

git restore src/insert.py
if [ ! -f "src/insert.previous.py" ]; then
    echo "Patching src/insert.py..."
    cp src/insert.py src/insert.previous.py
    cp src/insert.previous.py "$PARENT_DIR/install_patch_files/xApps/ad/src/insert.previous.py"
fi
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/xApps/ad/src/insert.py.patch"

git restore setup.py
if [ ! -f "setup.previous.py" ]; then
    echo "Patching setup.py..."
    cp setup.py setup.previous.py
    cp setup.previous.py "$PARENT_DIR/install_patch_files/xApps/ad/setup.previous.py"
fi
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/xApps/ad/setup.py.patch"

# Set the token in src/ad_config.ini
if grep -q "token *= *.*" src/ad_config.ini; then
    echo "Setting the InfluxDB token in src/ad_config.ini..."
    sed -i "s/token *= *.*$/token = $INFLUXDB_TOKEN/g" src/ad_config.ini
else
    echo "Could not find 'token = *' in src/ad_config.ini"
fi

echo "Patch completed for Anamoly Detection xApp (ad)."

echo "Creating and modifying the configuration file xapp-descriptor/config_updated.json and xapp-descriptor/schema.json..."
# Check if jq is installed; if not, install it
if ! command -v jq &>/dev/null; then
    echo "Installing jq..."
    sudo apt-get update
    APTVARS="NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive"
    sudo env $APTVARS apt-get install -y jq
fi

FILE="xapp-descriptor/config_updated.json"
sudo rm -rf "$FILE"
cp xapp-descriptor/config.json "$FILE"
# Modify the required fields using jq and overwrite the original file
jq '.containers[0].image.tag = "latest" |
    .containers[0].image.registry = "127.0.0.1:80" |
    .containers[0].image.name = "ad"' "$FILE" >tmp.$$.json && mv tmp.$$.json "$FILE"

# Create the default schema.json if it doesn't exist
if [ ! -f "xapp-descriptor/schema.json" ]; then
    FILE="xapp-descriptor/schema.json"
    echo "{}" >$FILE
    jq '. | .["$schema"] = "http://json-schema.org/draft-07/schema#" |
        . | .["$id"] = "#/controls" |
        . | .["type"] = "object" |
        . | .["title"] = "Controls Section Schema" |
        . | .["required"] = [] |
        . | .["properties"] = {}' "$FILE" >tmp.$$.json && mv tmp.$$.json "$FILE"
fi

# Check if docker is accessible from the current user, and if not, repair its permissions
if [ -z "$FIXED_DOCKER_PERMS" ]; then
    if ! OUTPUT=$(docker info 2>&1); then
        if echo "$OUTPUT" | grep -qiE 'permission denied|cannot connect to the docker daemon'; then
            echo "Docker permissions will repair on reboot."
            sudo groupadd -f docker
            if [ -n "$SUDO_USER" ]; then
                sudo usermod -aG docker "${SUDO_USER:-root}"
            else
                sudo usermod -aG docker "${USER:-root}"
            fi
            # Rather than requiring a reboot to apply docker permissions, set the docker group and re-run the parent script
            export FIXED_DOCKER_PERMS=1
            if ! command -v sg &>/dev/null; then
                echo
                echo "WARNING: Could not find set group (sg) command, docker may fail without sudo until the system reboots."
                echo
            else
                exec sg docker -c "$(printf '%q ' "$CURRENT_DIR/$0" "$@")"
            fi
        fi
    fi
fi

# Run a sudo command every minute to ensure script execution without user interaction
"$PARENT_DIR/install_scripts/start_sudo_refresh.sh"
trap '"$PARENT_DIR/install_scripts/stop_sudo_refresh.sh" 2>/dev/null || true' EXIT

BUILD_ARGS=()
IMPORT_ARGS=()
case "$(uname -m)" in
aarch64 | arm64)
    "$PARENT_DIR/install_scripts/ensure_amd64_emulation.sh"
    BUILD_ARGS=(--platform linux/amd64)
    IMPORT_ARGS=(--platform linux/amd64)
    ;;
esac

AD_NEWER_FILE=$([ -f ad.tar ] && find Dockerfile setup.py src -type f -newer ad.tar -print -quit || true)
if [ ! -f ad.tar ] || [ -n "$AD_NEWER_FILE" ]; then
    docker build "${BUILD_ARGS[@]}" --network host -t 127.0.0.1:80/ad:latest .
    docker save -o ad.tar 127.0.0.1:80/ad:latest
    sudo chmod 755 ad.tar
    sudo chown "${SUDO_USER:-$USER}" ad.tar
else
    echo "Anamoly Detection xApp (ad) is already built, skipping."
fi

sudo ctr -n=k8s.io image import "${IMPORT_ARGS[@]}" ad.tar

echo "Onboarding the Anamoly Detection xApp (ad)..."
OUTPUT=$(sudo dms_cli onboard ./xapp-descriptor/config_updated.json ./xapp-descriptor/schema.json)
echo $OUTPUT
if echo "$OUTPUT" | grep -q '"status": "Created"'; then
    echo "Onboarding successful: status is 'Created'."
else
    echo "Onboarding failed or 'Created' status not found."
    exit 1
fi

echo "Checking if namespace 'ricxapp' exists..."
if ! kubectl get namespace ricxapp &>/dev/null; then
    echo "Namespace 'ricxapp' does not exist. Creating it..."
    kubectl create namespace ricxapp
fi

echo "Uninstalling application 'ad' if it exists..."
UNINSTALL_OUTPUT=$(dms_cli uninstall ad ricxapp 2>&1) || true
if echo "$UNINSTALL_OUTPUT" | grep -q 'release: not found\|No Xapp to uninstall' || true; then
    echo "Application ad not found or already uninstalled."
else
    echo "$UNINSTALL_OUTPUT"
fi

XAPP_VERSION=$(dms_cli get_charts_list | jq -r '.["ad"][0].version')

echo "Installing application 'ad'..."
OUTPUT=$(dms_cli install ad $XAPP_VERSION ricxapp) || echo "Failed to install ad xApp with dms_cli."
echo "$OUTPUT"
if echo "$OUTPUT" | grep -qE '"?status"?:\s*"?\bOK\b"?'; then
    echo "Application successfully deployed."
else
    echo "Application failed to deploy."
    exit 1
fi

echo "Starting AD sample data loader inside the xApp pod..."
kubectl rollout status deployment/ricxapp-ad -n ricxapp --timeout=120s
POD_NAME=$(kubectl get pods -n ricxapp -l app=ricxapp-ad -o json | jq -er 'first(.items[] | select(.metadata.deletionTimestamp == null and any(.status.conditions[]?; .type == "Ready" and .status == "True")) | .metadata.name)')
kubectl exec -n ricxapp "$POD_NAME" -- /bin/sh -c "cd /src && setsid -f flock -n -F /tmp/ad_insert.lock /bin/sh -c 'exec python3 insert.py >/tmp/ad_insert.log 2>&1 </dev/null'"

cd "$PARENT_DIR"

# Stop the sudo timeout refresher, it is no longer necessary to run
./install_scripts/stop_sudo_refresh.sh

stty sane || true
echo
echo
echo "################################################################################"
echo "# Successfully installed Anamoly Detection xApp (ad)                           #"
echo "################################################################################"

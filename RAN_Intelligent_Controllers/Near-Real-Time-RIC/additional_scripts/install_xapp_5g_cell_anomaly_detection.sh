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

# Run this script to build and deploy the 5G Cell Anamoly Detection xApp (ad-cell) in the Near-Real-Time RIC.
# More information can be found at: https://github.com/o-ran-sc/ric-app-ad-cell and https://docs.o-ran-sc.org/projects/o-ran-sc-ric-app-ad/en/latest/overview.html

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

if [ ! -d "ad-cell" ]; then
    echo "Cloning 5G Cell Anamoly Detection xApp (ad-cell)..."
    ./../install_scripts/git_clone.sh https://gerrit.o-ran-sc.org/r/ric-app/ad-cell.git --https
fi

cd ad-cell

################################################################################
# Patching the 5G Cell Anamoly Detection xApp (ad-cell)                        #
################################################################################

INFLUXDB_TOKEN_PATH="$PARENT_DIR/influxdb_auth_token.json"
if [ ! -f "$INFLUXDB_TOKEN_PATH" ]; then
    echo "Creating an InfluxDB token to influxdb_auth_token.json..."
    kubectl exec -it r4-influxdb-influxdb2-0 --namespace ricplt -- influx auth create --org influxdata --all-access --json >"$INFLUXDB_TOKEN_PATH"
fi
INFLUXDB_TOKEN=$(jq -r '.token' "$INFLUXDB_TOKEN_PATH")

git restore src/configuration/config.ini
if [ ! -f "src/configuration/config.previous.ini" ]; then
    echo "Patching src/configuration/config.ini..."
    cp src/configuration/config.ini src/configuration/config.previous.ini
    cp src/configuration/config.previous.ini "$PARENT_DIR/install_patch_files/xApps/ad-cell/src/configuration/config.previous.ini"
fi
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/xApps/ad-cell/src/configuration/config.ini.patch"

git restore src/manager/InfluxDBManager.py
if [ ! -f "src/manager/InfluxDBManager.previous.py" ]; then
    echo "Patching src/manager/InfluxDBManager.py..."
    cp src/manager/InfluxDBManager.py src/manager/InfluxDBManager.previous.py
    cp src/manager/InfluxDBManager.previous.py "$PARENT_DIR/install_patch_files/xApps/ad-cell/src/manager/InfluxDBManager.previous.py"
fi
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/xApps/ad-cell/src/manager/InfluxDBManager.py.patch"

# Set the token in src/ad_config.ini
if grep -q "INFLUX_TOKEN *= *.*" src/configuration/config.ini; then
    echo "Setting the InfluxDB token in src/configuration/config.ini..."
    sed -i "s/INFLUX_TOKEN *= *.*$/INFLUX_TOKEN = $INFLUXDB_TOKEN/g" src/configuration/config.ini
else
    echo "Could not find 'INFLUX_TOKEN = *' in src/configuration/config.ini."
fi

echo "Patch completed for 5G Cell Anamoly Detection xApp (ad-cell)."

echo "Creating and modifying the configuration file init/config-file_updated.json..."
# Check if jq is installed; if not, install it
if ! command -v jq &>/dev/null; then
    echo "Installing jq..."
    sudo apt-get update
    APTVARS="NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive"
    sudo env $APTVARS apt-get install -y jq
fi

FILE="init/config-file_updated.json"
sudo rm -rf "$FILE"
cp init/config-file.json "$FILE"
# Modify the required fields using jq and overwrite the original file
jq '.containers[0].image.tag = "latest" |
    .containers[0].image.registry = "127.0.0.1:80" |
    .containers[0].image.name = "ad-cell"' "$FILE" >tmp.$$.json && mv tmp.$$.json "$FILE"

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

AD_CELL_NEWER_FILE=$([ -f ad-cell.tar ] && find Dockerfile setup.py src -type f -newer ad-cell.tar -print -quit || true)
if [ ! -f ad-cell.tar ] || [ -n "$AD_CELL_NEWER_FILE" ]; then
    docker build "${BUILD_ARGS[@]}" --network host -t 127.0.0.1:80/ad-cell:latest .
    docker save -o ad-cell.tar 127.0.0.1:80/ad-cell:latest
    sudo chmod 755 ad-cell.tar
    sudo chown "${SUDO_USER:-$USER}" ad-cell.tar
else
    echo "5G Cell Anamoly Detection xApp (ad-cell) is already built, skipping."
fi

sudo ctr -n=k8s.io image import "${IMPORT_ARGS[@]}" ad-cell.tar

echo "Onboarding the 5G Cell Anamoly Detection xApp (ad-cell)..."
OUTPUT=$(sudo dms_cli onboard ./init/config-file_updated.json ./init/schema.json)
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

echo "Uninstalling application 'ad-cell' if it exists..."
UNINSTALL_OUTPUT=$(dms_cli uninstall ad-cell ricxapp 2>&1) || true
if echo "$UNINSTALL_OUTPUT" | grep -q 'release: not found\|No Xapp to uninstall' || true; then
    echo "Application ad-cell not found or already uninstalled."
else
    echo "$UNINSTALL_OUTPUT"
fi

XAPP_VERSION=$(dms_cli get_charts_list | jq -r '.["ad-cell"][0].version')

echo "Installing application 'ad-cell'..."
OUTPUT=$(dms_cli install ad-cell $XAPP_VERSION ricxapp) || echo "Failed to install ad-cell xApp with dms_cli."
echo "$OUTPUT"
if echo "$OUTPUT" | grep -qE '"?status"?:\s*"?\bOK\b"?'; then
    echo "Application successfully deployed."
else
    echo "Application failed to deploy."
    exit 1
fi

cd "$PARENT_DIR"

# Stop the sudo timeout refresher, it is no longer necessary to run
./install_scripts/stop_sudo_refresh.sh

stty sane || true
echo
echo
echo "################################################################################"
echo "# Successfully installed 5G Cell Anomaly Detection xApp (ad-cell)              #"
echo "################################################################################"

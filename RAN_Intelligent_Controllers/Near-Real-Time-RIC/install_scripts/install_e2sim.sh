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

# Exit immediately if a command fails
set -e

CURRENT_DIR=$(pwd)
SCRIPT_DIR=$(dirname "$(realpath "$0")")
PARENT_DIR=$(dirname "$SCRIPT_DIR")
cd "$PARENT_DIR"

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

# Set the RAN Function ID if not set
if [ -z "$RAN_FUNC_ID" ]; then
    export RAN_FUNC_ID="2"
fi

# Set docker's DNS server then restart docker
sudo ./install_scripts/update_docker_dns.sh

# AMD64 emulation is needed for O-RAN SC E2 simulator on ARM64
"$SCRIPT_DIR/ensure_amd64_emulation.sh"

APTVARS="NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive"
sudo env $APTVARS apt-get install -y cmake g++ libsctp-dev
cd e2-interface
if ! git apply --reverse --check --ignore-whitespace "$PARENT_DIR/install_patch_files/e2-interface/e2sim/Dockerfile_kpm.patch" 2>/dev/null; then
    git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/e2-interface/e2sim/Dockerfile_kpm.patch"
fi
git show "HEAD:e2sim/Dockerfile_kpm" >"$PARENT_DIR/install_patch_files/e2-interface/e2sim/Dockerfile_kpm.previous"

# Patch the E2 simulator with source code developed by Abdul Fikih Kurnia in https://hackmd.io/@abdfikih/BkIeoH9D0
git show "HEAD:e2sim/src/messagerouting/e2ap_message_handler.cpp" >"$PARENT_DIR/install_patch_files/e2-interface/e2sim/src/messagerouting/e2ap_message_handler.previous.cpp"
if [ -e e2sim/src/messagerouting/e2ap_message_handler.cpp ] && [ ! -w e2sim/src/messagerouting/e2ap_message_handler.cpp ]; then
    sudo chown "${SUDO_USER:-$USER}" e2sim/src/messagerouting/e2ap_message_handler.cpp
fi
cp "$PARENT_DIR/install_patch_files/e2-interface/e2sim/src/messagerouting/e2ap_message_handler.cpp" e2sim/src/messagerouting/e2ap_message_handler.cpp

git show "HEAD:e2sim/e2sm_examples/kpm_e2sm/reports.json" >"$PARENT_DIR/install_patch_files/e2-interface/e2sim/e2sm_examples/kpm_e2sm/reports.previous.json"
if [ -e e2sim/e2sm_examples/kpm_e2sm/reports.json ] && [ ! -w e2sim/e2sm_examples/kpm_e2sm/reports.json ]; then
    sudo chown "${SUDO_USER:-$USER}" e2sim/e2sm_examples/kpm_e2sm/reports.json
fi
cp "$PARENT_DIR/install_patch_files/e2-interface/e2sim/e2sm_examples/kpm_e2sm/reports.json" e2sim/e2sm_examples/kpm_e2sm/reports.json

git show "HEAD:e2sim/e2sm_examples/kpm_e2sm/src/kpm/encode_kpm.cpp" >"$PARENT_DIR/install_patch_files/e2-interface/e2sim/e2sm_examples/kpm_e2sm/src/kpm/encode_kpm.previous.cpp"
if [ -e e2sim/e2sm_examples/kpm_e2sm/src/kpm/encode_kpm.cpp ] && [ ! -w e2sim/e2sm_examples/kpm_e2sm/src/kpm/encode_kpm.cpp ]; then
    sudo chown "${SUDO_USER:-$USER}" e2sim/e2sm_examples/kpm_e2sm/src/kpm/encode_kpm.cpp
fi
cp "$PARENT_DIR/install_patch_files/e2-interface/e2sim/e2sm_examples/kpm_e2sm/src/kpm/encode_kpm.cpp" e2sim/e2sm_examples/kpm_e2sm/src/kpm/encode_kpm.cpp

git show "HEAD:e2sim/e2sm_examples/kpm_e2sm/src/kpm/kpm_callbacks.cpp" >"$PARENT_DIR/install_patch_files/e2-interface/e2sim/e2sm_examples/kpm_e2sm/src/kpm/kpm_callbacks.previous.cpp"
if [ -e e2sim/e2sm_examples/kpm_e2sm/src/kpm/kpm_callbacks.cpp ] && [ ! -w e2sim/e2sm_examples/kpm_e2sm/src/kpm/kpm_callbacks.cpp ]; then
    sudo chown "${SUDO_USER:-$USER}" e2sim/e2sm_examples/kpm_e2sm/src/kpm/kpm_callbacks.cpp
fi
cp "$PARENT_DIR/install_patch_files/e2-interface/e2sim/e2sm_examples/kpm_e2sm/src/kpm/kpm_callbacks.cpp" e2sim/e2sm_examples/kpm_e2sm/src/kpm/kpm_callbacks.cpp

cd "$PARENT_DIR"
DOCKER_FILE_PATH="e2-interface/e2sim/Dockerfile_kpm_updated"
if [ -e "$DOCKER_FILE_PATH" ] && [ ! -w "$DOCKER_FILE_PATH" ]; then
    sudo chown "${SUDO_USER:-$USER}" "$DOCKER_FILE_PATH"
fi
cp e2-interface/e2sim/Dockerfile_kpm "$DOCKER_FILE_PATH"
./install_scripts/revise_e2sim_dockerfile.sh "$DOCKER_FILE_PATH"

cd e2-interface/e2sim/

mkdir -p build
sudo chown --recursive "${SUDO_USER:-$USER}" build
cd build/
cmake .. -DDEV_PKG=0
make -j"$(nproc)" package
cmake .. -DDEV_PKG=1
make -j"$(nproc)" package
for PACKAGE in *.deb; do
    if [ -e "../e2sm_examples/kpm_e2sm/$PACKAGE" ] && [ ! -w "../e2sm_examples/kpm_e2sm/$PACKAGE" ]; then
        sudo chown "${SUDO_USER:-$USER}" "../e2sm_examples/kpm_e2sm/$PACKAGE"
    fi
done
cp *.deb ../e2sm_examples/kpm_e2sm/
cd ../
docker build --platform linux/amd64 --build-arg CONTAINER_PULL_REGISTRY=nexus3.o-ran-sc.org:10002 -t oransim:0.0.999 -f Dockerfile_kpm_updated .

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
cd "$PARENT_DIR"

if [ ! -d dep ]; then
    echo "dep directory not found. Please ensure the repository has been cloned."
    exit 1
fi

cd dep

PATCH=$(git diff --unified=2 HEAD -- smo-install/scripts/layer-0/0-setup-charts-museum.sh)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/dep/smo-install/scripts/layer-0/0-setup-charts-museum.sh.patch"
fi
git show "HEAD:smo-install/scripts/layer-0/0-setup-charts-museum.sh" >"$PARENT_DIR/install_patch_files/dep/smo-install/scripts/layer-0/0-setup-charts-museum.sh.previous"

PATCH=$(git diff --unified=2 HEAD -- smo-install/scripts/layer-0/0-setup-helm3.sh)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/dep/smo-install/scripts/layer-0/0-setup-helm3.sh.patch"
fi
git show "HEAD:smo-install/scripts/layer-0/0-setup-helm3.sh" >"$PARENT_DIR/install_patch_files/dep/smo-install/scripts/layer-0/0-setup-helm3.sh.previous"

PATCH=$(git diff --unified=2 HEAD -- smo-install/scripts/layer-1/1-build-all-charts.sh)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/dep/smo-install/scripts/layer-1/1-build-all-charts.sh.patch"
fi
git show "HEAD:smo-install/scripts/layer-1/1-build-all-charts.sh" >"$PARENT_DIR/install_patch_files/dep/smo-install/scripts/layer-1/1-build-all-charts.sh.previous"

PATCH=$(git diff --unified=2 HEAD -- smo-install/scripts/sub-scripts/build-oran.sh)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/dep/smo-install/scripts/sub-scripts/build-oran.sh.patch"
fi
git show "HEAD:smo-install/scripts/sub-scripts/build-oran.sh" >"$PARENT_DIR/install_patch_files/dep/smo-install/scripts/sub-scripts/build-oran.sh.previous"

PATCH=$(git diff --unified=2 HEAD -- smo-install/scripts/sub-scripts/install-nonrtric.sh)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/dep/smo-install/scripts/sub-scripts/install-nonrtric.sh.patch"
fi
git show "HEAD:smo-install/scripts/sub-scripts/install-nonrtric.sh" >"$PARENT_DIR/install_patch_files/dep/smo-install/scripts/sub-scripts/install-nonrtric.sh.previous"

PATCH=$(git diff --unified=2 HEAD -- smo-install/scripts/sub-scripts/install-smo.sh)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/dep/smo-install/scripts/sub-scripts/install-smo.sh.patch"
fi
git show "HEAD:smo-install/scripts/sub-scripts/install-smo.sh" >"$PARENT_DIR/install_patch_files/dep/smo-install/scripts/sub-scripts/install-smo.sh.previous"

PATCH=$(git diff --unified=2 HEAD -- smo-install/scripts/layer-2/2-install-oran.sh)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/dep/smo-install/scripts/layer-2/2-install-oran.sh.patch"
fi
git show "HEAD:smo-install/scripts/layer-2/2-install-oran.sh" >"$PARENT_DIR/install_patch_files/dep/smo-install/scripts/layer-2/2-install-oran.sh.previous"

cd smo-install/onap_oom
PATCH=$(git diff --unified=2 HEAD -- kubernetes/helm/plugins/deploy/deploy.sh)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/dep/smo-install/onap_oom/kubernetes/helm/plugins/deploy/deploy.sh.patch"
fi
git show "HEAD:kubernetes/helm/plugins/deploy/deploy.sh" >"$PARENT_DIR/install_patch_files/dep/smo-install/onap_oom/kubernetes/helm/plugins/deploy/deploy.sh.previous"

if [ -d "$PARENT_DIR/dep/ric-dep" ]; then
    cd "$PARENT_DIR/dep/ric-dep"
    if ! git diff --quiet HEAD -- bin/install_k8s_and_helm.sh; then
        cp bin/install_k8s_and_helm.sh "$PARENT_DIR/install_patch_files/dep/ric-dep/bin/install_k8s_and_helm.sh"
    fi
    git show "HEAD:bin/install_k8s_and_helm.sh" >"$PARENT_DIR/install_patch_files/dep/ric-dep/bin/install_k8s_and_helm.sh.previous"
fi

if [ -d "$PARENT_DIR/rappmanager" ]; then
    cd "$PARENT_DIR/rappmanager"
    if ! git diff --quiet HEAD -- sample-rapp-generator/generate.sh; then
        cp sample-rapp-generator/generate.sh "$PARENT_DIR/install_patch_files/rappmanager/sample-rapp-generator/generate.sh"
    fi
    git show "HEAD:sample-rapp-generator/generate.sh" >"$PARENT_DIR/install_patch_files/rappmanager/sample-rapp-generator/generate.sh.previous"
fi

echo "Successfully updated the Non-RT RIC patch files."

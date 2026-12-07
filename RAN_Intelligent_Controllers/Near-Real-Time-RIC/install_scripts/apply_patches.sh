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

cd ric-dep

echo "Copying over install_k8s_and_helm.sh..."
git show "HEAD:bin/install_k8s_and_helm.sh" >"$PARENT_DIR/install_patch_files/ric-dep/bin/install_k8s_and_helm.sh.previous"
if [ -e bin/install_k8s_and_helm.sh ] && [ ! -w bin/install_k8s_and_helm.sh ]; then
    sudo chown "${SUDO_USER:-$USER}" bin/install_k8s_and_helm.sh
fi
cp "$PARENT_DIR/install_patch_files/ric-dep/bin/install_k8s_and_helm.sh" bin/install_k8s_and_helm.sh
cp "$PARENT_DIR/install_patch_files/ric-dep/bin/install_k8s_and_helm.sh.previous" bin/install_k8s_and_helm.sh.previous

# Patch ChartMuseum architecture selection and servecm startup
echo "Patching ChartMuseum installation and servecm readiness..."
if ! git apply --reverse --check --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/bin/install_common_templates_to_helm.sh.patch" 2>/dev/null; then
    git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/bin/install_common_templates_to_helm.sh.patch"
fi
git show "HEAD:bin/install_common_templates_to_helm.sh" >"$PARENT_DIR/install_patch_files/ric-dep/bin/install_common_templates_to_helm.sh.previous"

# The following patches ensure that the e2term RMR has "alpha"
echo "Patching getConfigmap.go and configmap.yaml so that E2 nodes don't disconnect..."
if ! git apply --reverse --check --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/depRicKubernetesOperator/internal/controller/getConfigmap.go.patch" 2>/dev/null; then
    git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/depRicKubernetesOperator/internal/controller/getConfigmap.go.patch"
fi
git show "HEAD:depRicKubernetesOperator/internal/controller/getConfigmap.go" >"$PARENT_DIR/install_patch_files/ric-dep/depRicKubernetesOperator/internal/controller/getConfigmap.previous.go"

if ! git apply --reverse --check --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/helm/e2mgr/templates/configmap.yaml.patch" 2>/dev/null; then
    git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/helm/e2mgr/templates/configmap.yaml.patch"
fi
git show "HEAD:helm/e2mgr/templates/configmap.yaml" >"$PARENT_DIR/install_patch_files/ric-dep/helm/e2mgr/templates/configmap.previous.yaml"

if ! git apply --reverse --check --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/e2mgr/templates/configmap.yaml.patch" 2>/dev/null; then
    git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/e2mgr/templates/configmap.yaml.patch"
fi
git show "HEAD:new-installer/helm/charts/nearrtric/e2mgr/templates/configmap.yaml" >"$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/e2mgr/templates/configmap.previous.yaml"

echo "Patching E2 termination seed routes..."
if ! git apply --reverse --check --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/e2_bootstrap.patch" 2>/dev/null; then
    git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/e2_bootstrap.patch"
fi

echo "Patching rtmgr route templates for valid and reliable E2 routes..."
if ! git apply --reverse --check --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/helm/rtmgr/templates/config.yaml.patch" 2>/dev/null; then
    git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/helm/rtmgr/templates/config.yaml.patch"
fi
git show "HEAD:helm/rtmgr/templates/config.yaml" >"$PARENT_DIR/install_patch_files/ric-dep/helm/rtmgr/templates/config.previous.yaml"

if ! git apply --reverse --check --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/helm/rtmgr/templates/deployment.yaml.patch" 2>/dev/null; then
    git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/helm/rtmgr/templates/deployment.yaml.patch"
fi
git show "HEAD:helm/rtmgr/templates/deployment.yaml" >"$PARENT_DIR/install_patch_files/ric-dep/helm/rtmgr/templates/deployment.previous.yaml"

if ! git apply --reverse --check --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/rtmgr/templates/config.yaml.patch" 2>/dev/null; then
    git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/rtmgr/templates/config.yaml.patch"
fi
git show "HEAD:new-installer/helm/charts/nearrtric/rtmgr/templates/config.yaml" >"$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/rtmgr/templates/config.previous.yaml"

if ! git apply --reverse --check --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/rtmgr/templates/deployment.yaml.patch" 2>/dev/null; then
    git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/rtmgr/templates/deployment.yaml.patch"
fi
git show "HEAD:new-installer/helm/charts/nearrtric/rtmgr/templates/deployment.yaml" >"$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/rtmgr/templates/deployment.previous.yaml"

# Remove unchanged backups from Go and Helm source directories
if [ -f depRicKubernetesOperator/internal/controller/getConfigmap.previous.go ]; then
    # Older installations saved the Go backup with Unix line endings
    if ! cmp -s depRicKubernetesOperator/internal/controller/getConfigmap.previous.go "$PARENT_DIR/install_patch_files/ric-dep/depRicKubernetesOperator/internal/controller/getConfigmap.previous.go" &&
        ! cmp -s depRicKubernetesOperator/internal/controller/getConfigmap.previous.go <(sed 's/\r$//' "$PARENT_DIR/install_patch_files/ric-dep/depRicKubernetesOperator/internal/controller/getConfigmap.previous.go"); then
        echo "ERROR: Move depRicKubernetesOperator/internal/controller/getConfigmap.previous.go outside the source directory before continuing." >&2
        exit 1
    fi
    rm depRicKubernetesOperator/internal/controller/getConfigmap.previous.go
fi

if [ -f helm/e2mgr/templates/configmap.previous.yaml ]; then
    if ! cmp -s helm/e2mgr/templates/configmap.previous.yaml "$PARENT_DIR/install_patch_files/ric-dep/helm/e2mgr/templates/configmap.previous.yaml"; then
        echo "ERROR: Move helm/e2mgr/templates/configmap.previous.yaml outside the source directory before continuing." >&2
        exit 1
    fi
    rm helm/e2mgr/templates/configmap.previous.yaml
fi

if [ -f new-installer/helm/charts/nearrtric/e2mgr/templates/configmap.previous.yaml ]; then
    if ! cmp -s new-installer/helm/charts/nearrtric/e2mgr/templates/configmap.previous.yaml "$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/e2mgr/templates/configmap.previous.yaml"; then
        echo "ERROR: Move new-installer/helm/charts/nearrtric/e2mgr/templates/configmap.previous.yaml outside the source directory before continuing." >&2
        exit 1
    fi
    rm new-installer/helm/charts/nearrtric/e2mgr/templates/configmap.previous.yaml
fi

if [ -f helm/rtmgr/templates/config.previous.yaml ]; then
    if ! cmp -s helm/rtmgr/templates/config.previous.yaml "$PARENT_DIR/install_patch_files/ric-dep/helm/rtmgr/templates/config.previous.yaml"; then
        echo "ERROR: Move helm/rtmgr/templates/config.previous.yaml outside the source directory before continuing." >&2
        exit 1
    fi
    rm helm/rtmgr/templates/config.previous.yaml
fi

if [ -f helm/rtmgr/templates/deployment.previous.yaml ]; then
    if ! cmp -s helm/rtmgr/templates/deployment.previous.yaml "$PARENT_DIR/install_patch_files/ric-dep/helm/rtmgr/templates/deployment.previous.yaml"; then
        echo "ERROR: Move helm/rtmgr/templates/deployment.previous.yaml outside the source directory before continuing." >&2
        exit 1
    fi
    rm helm/rtmgr/templates/deployment.previous.yaml
fi

if [ -f new-installer/helm/charts/nearrtric/rtmgr/templates/config.previous.yaml ]; then
    if ! cmp -s new-installer/helm/charts/nearrtric/rtmgr/templates/config.previous.yaml "$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/rtmgr/templates/config.previous.yaml"; then
        echo "ERROR: Move new-installer/helm/charts/nearrtric/rtmgr/templates/config.previous.yaml outside the source directory before continuing." >&2
        exit 1
    fi
    rm new-installer/helm/charts/nearrtric/rtmgr/templates/config.previous.yaml
fi

if [ -f new-installer/helm/charts/nearrtric/rtmgr/templates/deployment.previous.yaml ]; then
    if ! cmp -s new-installer/helm/charts/nearrtric/rtmgr/templates/deployment.previous.yaml "$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/rtmgr/templates/deployment.previous.yaml"; then
        echo "ERROR: Move new-installer/helm/charts/nearrtric/rtmgr/templates/deployment.previous.yaml outside the source directory before continuing." >&2
        exit 1
    fi
    rm new-installer/helm/charts/nearrtric/rtmgr/templates/deployment.previous.yaml
fi

echo "Successfully patched ric-dep."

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
set -x

APTVARS="NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive"
if ! command -v realpath &>/dev/null; then
    echo "Package \"coreutils\" not found, installing..."
    sudo env $APTVARS apt-get install -y coreutils
fi

SCRIPT_DIR=$(dirname "$(realpath "$0")")
PARENT_DIR=$(dirname "$SCRIPT_DIR")
cd "$PARENT_DIR"

export_influx_patch() (
    local source=$1 previous=$2 filter=$3
    local dest="$PARENT_DIR/install_patch_files/xApps/${PWD##*/}"
    local tmp
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    mkdir -p "$tmp/a/${source%/*}" "$tmp/b/${source%/*}"
    git show "HEAD:$source" >"$tmp/a/$source"
    if ! sed -E "$filter" "$source" >"$tmp/b/$source"; then
        echo "ERROR: Could not remove the InfluxDB token from $source." >&2
        exit 1
    fi
    (cd "$tmp" && git diff --no-index --no-prefix -- "a/$source" "b/$source" >change) || [ "$?" -eq 1 ]
    cp "$tmp/a/$source" "$previous"
    cp "$tmp/a/$source" "$dest/$previous"
    if [ -s "$tmp/change" ]; then
        cp "$tmp/change" "$dest/$source.patch"
    fi
)

if [ ! -d ric-dep ]; then
    echo "ric-dep directory not found. Please ensure the repository has been cloned."
    exit 1
fi

if [ ! -d e2-interface ]; then
    echo "e2-interface directory not found. Please ensure the repository has been cloned."
    exit 1
fi

if [ ! -d xApps/kpimon-go ]; then
    echo "kpimon-go directory not found. Please ensure the repository has been cloned."
    exit 1
fi

if [ ! -d xApps/ad ]; then
    echo "ad directory not found. Please ensure the repository has been cloned."
    exit 1
fi

if [ ! -d xApps/ad-cell ]; then
    echo "ad-cell directory not found. Please ensure the repository has been cloned."
    exit 1
fi

if [ ! -d xApps/qp ]; then
    echo "qp directory not found. Please ensure the repository has been cloned."
    exit 1
fi

cd ric-dep

if ! git diff --quiet HEAD -- bin/install_k8s_and_helm.sh; then
    cp bin/install_k8s_and_helm.sh "$PARENT_DIR/install_patch_files/ric-dep/bin/install_k8s_and_helm.sh"
fi
git show "HEAD:bin/install_k8s_and_helm.sh" >"$PARENT_DIR/install_patch_files/ric-dep/bin/install_k8s_and_helm.sh.previous"

PATCH=$(git diff --unified=2 HEAD -- bin/install_common_templates_to_helm.sh)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/ric-dep/bin/install_common_templates_to_helm.sh.patch"
fi
git show "HEAD:bin/install_common_templates_to_helm.sh" >"$PARENT_DIR/install_patch_files/ric-dep/bin/install_common_templates_to_helm.sh.previous"

PATCH=$(git diff --unified=2 HEAD -- depRicKubernetesOperator/internal/controller/getConfigmap.go)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/ric-dep/depRicKubernetesOperator/internal/controller/getConfigmap.go.patch"
fi
git show "HEAD:depRicKubernetesOperator/internal/controller/getConfigmap.go" >"$PARENT_DIR/install_patch_files/ric-dep/depRicKubernetesOperator/internal/controller/getConfigmap.previous.go"

PATCH=$(git diff --unified=2 HEAD -- helm/e2mgr/templates/configmap.yaml)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/ric-dep/helm/e2mgr/templates/configmap.yaml.patch"
fi
git show "HEAD:helm/e2mgr/templates/configmap.yaml" >"$PARENT_DIR/install_patch_files/ric-dep/helm/e2mgr/templates/configmap.previous.yaml"

PATCH=$(git diff --unified=2 HEAD -- new-installer/helm/charts/nearrtric/e2mgr/templates/configmap.yaml)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/e2mgr/templates/configmap.yaml.patch"
fi
git show "HEAD:new-installer/helm/charts/nearrtric/e2mgr/templates/configmap.yaml" >"$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/e2mgr/templates/configmap.previous.yaml"

PATCH=$(git diff --unified=2 HEAD -- helm/e2term/templates/configmap.yaml new-installer/helm/charts/nearrtric/e2term/templates/configmap.yaml)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/ric-dep/e2_bootstrap.patch"
fi

PATCH=$(git diff --unified=2 HEAD -- helm/rtmgr/templates/config.yaml)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/ric-dep/helm/rtmgr/templates/config.yaml.patch"
fi
git show "HEAD:helm/rtmgr/templates/config.yaml" >"$PARENT_DIR/install_patch_files/ric-dep/helm/rtmgr/templates/config.previous.yaml"

PATCH=$(git diff --unified=2 HEAD -- helm/rtmgr/templates/deployment.yaml)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/ric-dep/helm/rtmgr/templates/deployment.yaml.patch"
fi
git show "HEAD:helm/rtmgr/templates/deployment.yaml" >"$PARENT_DIR/install_patch_files/ric-dep/helm/rtmgr/templates/deployment.previous.yaml"

PATCH=$(git diff --unified=2 HEAD -- new-installer/helm/charts/nearrtric/rtmgr/templates/config.yaml)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/rtmgr/templates/config.yaml.patch"
fi
git show "HEAD:new-installer/helm/charts/nearrtric/rtmgr/templates/config.yaml" >"$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/rtmgr/templates/config.previous.yaml"

PATCH=$(git diff --unified=2 HEAD -- new-installer/helm/charts/nearrtric/rtmgr/templates/deployment.yaml)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/rtmgr/templates/deployment.yaml.patch"
fi
git show "HEAD:new-installer/helm/charts/nearrtric/rtmgr/templates/deployment.yaml" >"$PARENT_DIR/install_patch_files/ric-dep/new-installer/helm/charts/nearrtric/rtmgr/templates/deployment.previous.yaml"

cd "$PARENT_DIR/e2-interface"

PATCH=$(git diff --unified=2 HEAD -- e2sim/Dockerfile_kpm)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/e2-interface/e2sim/Dockerfile_kpm.patch"
fi
git show "HEAD:e2sim/Dockerfile_kpm" >"$PARENT_DIR/install_patch_files/e2-interface/e2sim/Dockerfile_kpm.previous"

if ! git diff --quiet HEAD -- e2sim/src/messagerouting/e2ap_message_handler.cpp; then
    cp e2sim/src/messagerouting/e2ap_message_handler.cpp "$PARENT_DIR/install_patch_files/e2-interface/e2sim/src/messagerouting/e2ap_message_handler.cpp"
fi
git show "HEAD:e2sim/src/messagerouting/e2ap_message_handler.cpp" >"$PARENT_DIR/install_patch_files/e2-interface/e2sim/src/messagerouting/e2ap_message_handler.previous.cpp"

if ! git diff --quiet HEAD -- e2sim/e2sm_examples/kpm_e2sm/reports.json; then
    cp e2sim/e2sm_examples/kpm_e2sm/reports.json "$PARENT_DIR/install_patch_files/e2-interface/e2sim/e2sm_examples/kpm_e2sm/reports.json"
fi
git show "HEAD:e2sim/e2sm_examples/kpm_e2sm/reports.json" >"$PARENT_DIR/install_patch_files/e2-interface/e2sim/e2sm_examples/kpm_e2sm/reports.previous.json"

if ! git diff --quiet HEAD -- e2sim/e2sm_examples/kpm_e2sm/src/kpm/encode_kpm.cpp; then
    cp e2sim/e2sm_examples/kpm_e2sm/src/kpm/encode_kpm.cpp "$PARENT_DIR/install_patch_files/e2-interface/e2sim/e2sm_examples/kpm_e2sm/src/kpm/encode_kpm.cpp"
fi
git show "HEAD:e2sim/e2sm_examples/kpm_e2sm/src/kpm/encode_kpm.cpp" >"$PARENT_DIR/install_patch_files/e2-interface/e2sim/e2sm_examples/kpm_e2sm/src/kpm/encode_kpm.previous.cpp"

if ! git diff --quiet HEAD -- e2sim/e2sm_examples/kpm_e2sm/src/kpm/kpm_callbacks.cpp; then
    cp e2sim/e2sm_examples/kpm_e2sm/src/kpm/kpm_callbacks.cpp "$PARENT_DIR/install_patch_files/e2-interface/e2sim/e2sm_examples/kpm_e2sm/src/kpm/kpm_callbacks.cpp"
fi
git show "HEAD:e2sim/e2sm_examples/kpm_e2sm/src/kpm/kpm_callbacks.cpp" >"$PARENT_DIR/install_patch_files/e2-interface/e2sim/e2sm_examples/kpm_e2sm/src/kpm/kpm_callbacks.previous.cpp"

cd "$PARENT_DIR"

if [ -d appmgr ] && ! git -C appmgr diff --quiet -- xapp_orchestrater/dev/xapp_onboarder/xapp_onboarder/helm_controller/xApp_builder.py; then
    git -C appmgr diff -- xapp_orchestrater/dev/xapp_onboarder/xapp_onboarder/helm_controller/xApp_builder.py >"$PARENT_DIR/install_patch_files/appmgr/helm_install.patch"
fi

if [ -d xApps/hw-python ] && ! git -C xApps/hw-python diff --quiet -- src/manager/SdlManager.py src/manager/SubscriptionManager.py; then
    git -C xApps/hw-python diff -- src/manager/SdlManager.py src/manager/SubscriptionManager.py >"$PARENT_DIR/install_patch_files/xApps/hw-python/node_inventory.patch"
fi

# Maintain the ARM64 Rust replacement directly in install_patch_files/xApps/hw-rust/ci/Dockerfile.arm64
if [ -d xApps/hw-rust ]; then
    cd xApps/hw-rust
    PATCH=$(git diff --unified=2 HEAD -- ci/Dockerfile)
    if [ -n "$PATCH" ]; then
        printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/xApps/hw-rust/ci/Dockerfile.patch"
    fi
    git show "HEAD:ci/Dockerfile" >"$PARENT_DIR/install_patch_files/xApps/hw-rust/ci/Dockerfile.previous"
    cd "$PARENT_DIR"
fi

if [ -d xApps/hw-go ]; then
    cd xApps/hw-go
    # Maintain Dockerfile.patch directly because the installer changes the RMR version
    git show HEAD:Dockerfile >"$PARENT_DIR/install_patch_files/xApps/hw-go/Dockerfile.previous"
    cd "$PARENT_DIR"
fi

if [ -d xApps/rc ]; then
    cd xApps/rc
    PATCH=$(git diff --unified=2 HEAD -- Dockerfile)
    if [ -n "$PATCH" ]; then
        printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/xApps/rc/Dockerfile.patch"
    fi
    git show "HEAD:Dockerfile" >"$PARENT_DIR/install_patch_files/xApps/rc/Dockerfile.previous"
    cd "$PARENT_DIR"
fi

# Update KPI Monitor xApp patch files
cd xApps/kpimon-go

# Maintain Dockerfile.patch and Dockerfile.runtime.patch directly
git show HEAD:Dockerfile >"$PARENT_DIR/install_patch_files/xApps/kpimon-go/Dockerfile.previous"

PATCH=$(git diff --unified=2 HEAD -- e2sm/asn1/kpm2_0.asn)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/xApps/kpimon-go/e2sm/asn1/kpm2_0.asn.patch"
fi
git show HEAD:e2sm/asn1/kpm2_0.asn >"$PARENT_DIR/install_patch_files/xApps/kpimon-go/e2sm/asn1/kpm2_0.previous.asn"

if [ -f e2sm/headers/LogicalOR.h ]; then
    git diff --no-index -- /dev/null e2sm/headers/LogicalOR.h >"$PARENT_DIR/install_patch_files/xApps/kpimon-go/e2sm/headers/LogicalOR.h.patch" || [ "$?" -eq 1 ]
fi

if [ -f e2sm/headers/MatchingCondItem-Choice.h ]; then
    git diff --no-index -- /dev/null e2sm/headers/MatchingCondItem-Choice.h >"$PARENT_DIR/install_patch_files/xApps/kpimon-go/e2sm/headers/MatchingCondItem-Choice.h.patch" || [ "$?" -eq 1 ]
fi

PATCH=$(git diff --unified=2 HEAD -- e2sm/headers/MatchingCondItem.h)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/xApps/kpimon-go/e2sm/headers/MatchingCondItem.h.patch"
fi
git show HEAD:e2sm/headers/MatchingCondItem.h >"$PARENT_DIR/install_patch_files/xApps/kpimon-go/e2sm/headers/MatchingCondItem.previous.h"

if [ -f e2sm/lib/LogicalOR.c ]; then
    git diff --no-index -- /dev/null e2sm/lib/LogicalOR.c >"$PARENT_DIR/install_patch_files/xApps/kpimon-go/e2sm/lib/LogicalOR.c.patch" || [ "$?" -eq 1 ]
fi

if [ -f e2sm/lib/MatchingCondItem-Choice.c ]; then
    git diff --no-index -- /dev/null e2sm/lib/MatchingCondItem-Choice.c >"$PARENT_DIR/install_patch_files/xApps/kpimon-go/e2sm/lib/MatchingCondItem-Choice.c.patch" || [ "$?" -eq 1 ]
fi

PATCH=$(git diff --unified=2 HEAD -- e2sm/lib/MatchingCondItem.c)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/xApps/kpimon-go/e2sm/lib/MatchingCondItem.c.patch"
fi
git show HEAD:e2sm/lib/MatchingCondItem.c >"$PARENT_DIR/install_patch_files/xApps/kpimon-go/e2sm/lib/MatchingCondItem.previous.c"

PATCH=$(git diff --unified=2 HEAD -- e2sm/wrapper.c)
if [ -n "$PATCH" ]; then
    printf '%s\n' "$PATCH" | sed 's/^ $//' >"$PARENT_DIR/install_patch_files/xApps/kpimon-go/e2sm/wrapper.c.patch"
fi
git show HEAD:e2sm/wrapper.c >"$PARENT_DIR/install_patch_files/xApps/kpimon-go/e2sm/wrapper.previous.c"

# Maintain control/control.go.patch directly with empty InfluxDB token
git show HEAD:control/control.go >"$PARENT_DIR/install_patch_files/xApps/kpimon-go/control/control.previous.go"

cd "$PARENT_DIR"

# Update Anomaly Detection xApp patch files
cd xApps/ad

if ! git diff --quiet -- src/ad_train.py; then
    git diff -- src/ad_train.py >"$PARENT_DIR/install_patch_files/xApps/ad/src/ad_train.py.patch"
fi

if ! git diff --quiet -- src/ad_model.py; then
    git diff -- src/ad_model.py >"$PARENT_DIR/install_patch_files/xApps/ad/src/ad_model.py.patch"
fi

if ! git diff --quiet -- Dockerfile; then
    git diff -- Dockerfile >"$PARENT_DIR/install_patch_files/xApps/ad/Dockerfile.patch"
fi

if ! git diff --quiet HEAD -- setup.py; then
    git diff HEAD -- setup.py >"$PARENT_DIR/install_patch_files/xApps/ad/setup.py.patch"
    git show "HEAD:setup.py" >"$PARENT_DIR/install_patch_files/xApps/ad/setup.previous.py"
    cp "$PARENT_DIR/install_patch_files/xApps/ad/setup.previous.py" setup.previous.py
fi

if ! git diff --quiet src/ad_config.ini; then
    export_influx_patch src/ad_config.ini src/ad_config.previous.ini 's/^([[:space:]]*token[[:space:]]*=).*/\1/'
fi

if ! git diff --quiet HEAD -- src/database.py; then
    git diff HEAD -- src/database.py >"$PARENT_DIR/install_patch_files/xApps/ad/src/database.py.patch"
    git show "HEAD:src/database.py" >"$PARENT_DIR/install_patch_files/xApps/ad/src/database.previous.py"
    cp "$PARENT_DIR/install_patch_files/xApps/ad/src/database.previous.py" src/database.previous.py
fi

if ! git diff --quiet HEAD -- src/insert.py; then
    git diff HEAD -- src/insert.py >"$PARENT_DIR/install_patch_files/xApps/ad/src/insert.py.patch"
    git show "HEAD:src/insert.py" >"$PARENT_DIR/install_patch_files/xApps/ad/src/insert.previous.py"
    cp "$PARENT_DIR/install_patch_files/xApps/ad/src/insert.previous.py" src/insert.previous.py
fi

cd "$PARENT_DIR"

# Update 5G Cell Anomaly Detection xApp patch files
cd xApps/ad-cell

if ! git diff --quiet src/configuration/config.ini; then
    export_influx_patch src/configuration/config.ini src/configuration/config.previous.ini 's/^([[:space:]]*INFLUX_TOKEN[[:space:]]*=).*/\1/'
fi

if ! git diff --quiet HEAD -- src/manager/InfluxDBManager.py; then
    git diff HEAD -- src/manager/InfluxDBManager.py >"$PARENT_DIR/install_patch_files/xApps/ad-cell/src/manager/InfluxDBManager.py.patch"
    git show "HEAD:src/manager/InfluxDBManager.py" >"$PARENT_DIR/install_patch_files/xApps/ad-cell/src/manager/InfluxDBManager.previous.py"
    cp "$PARENT_DIR/install_patch_files/xApps/ad-cell/src/manager/InfluxDBManager.previous.py" src/manager/InfluxDBManager.previous.py
fi

cd "$PARENT_DIR"

# Update QoE Predictor xApp patch files
cd xApps/qp

if ! git diff --quiet -- Dockerfile; then
    git diff -- Dockerfile >"$PARENT_DIR/install_patch_files/xApps/qp/Dockerfile.patch"
fi

if ! git diff --quiet HEAD -- insert.py; then
    git diff HEAD -- insert.py >"$PARENT_DIR/install_patch_files/xApps/qp/insert.py.patch"
    git show "HEAD:insert.py" >"$PARENT_DIR/install_patch_files/xApps/qp/insert.previous.py"
    cp "$PARENT_DIR/install_patch_files/xApps/qp/insert.previous.py" insert.previous.py
fi

if ! git diff --quiet HEAD -- setup.py; then
    git diff HEAD -- setup.py >"$PARENT_DIR/install_patch_files/xApps/qp/setup.py.patch"
    git show "HEAD:setup.py" >"$PARENT_DIR/install_patch_files/xApps/qp/setup.previous.py"
    cp "$PARENT_DIR/install_patch_files/xApps/qp/setup.previous.py" setup.previous.py
fi

if ! git diff --quiet HEAD -- src/database.py; then
    git diff HEAD -- src/database.py >"$PARENT_DIR/install_patch_files/xApps/qp/src/database.py.patch"
    git show "HEAD:src/database.py" >"$PARENT_DIR/install_patch_files/xApps/qp/src/database.previous.py"
    cp "$PARENT_DIR/install_patch_files/xApps/qp/src/database.previous.py" src/database.previous.py
fi

if ! git diff --quiet src/qp_config.ini; then
    export_influx_patch src/qp_config.ini src/qp_config.previous.ini 's/^([[:space:]]*token[[:space:]]*=).*/\1/'
fi

cd "$PARENT_DIR"

echo "Successfully updated the Near-RT RIC patch files."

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

CURRENT_DIR=$(pwd)
SCRIPT_DIR=$(dirname "$(realpath "$0")")
cd "$SCRIPT_DIR"

ASSUME_YES=false
for ARG in "$@"; do
    case "$ARG" in
    -y | --yes) ASSUME_YES=true ;;
    esac
done

echo "Installing Non-Real-Time RAN Intelligent Controller (O-RAN SC)..."

# Check CPU topology compatibility
CPU_TOPOLOGY_AVAILABLE=false
for CPU in /sys/devices/system/cpu/cpu[0-9]*; do
    if [ -r "$CPU/topology/core_id" ]; then
        CPU_TOPOLOGY_AVAILABLE=true
        break
    fi
done
if [ "$CPU_TOPOLOGY_AVAILABLE" = false ]; then
    echo "WARNING: CPU topology information is missing from sysfs (kernel: $(uname -r))."
    echo "Kubernetes may fail to initialize its CPU manager. Consider using a different Linux kernel."
    if [ "$ASSUME_YES" = false ]; then
        if ! read -r -p "Continue with installation? [y/N]: " RESPONSE || [[ ! "$RESPONSE" =~ ^[Yy]([Ee][Ss])?$ ]]; then
            exit 1
        fi
    fi
fi

# Modifies the needrestart configuration to suppress interactive prompts
if [ -d /etc/needrestart ]; then
    sudo install -d -m 0755 /etc/needrestart/conf.d
    sudo tee /etc/needrestart/conf.d/99-no-auto-restart.conf >/dev/null <<'EOF'
# Disable automatic restarts during apt operations
$nrconf{restart} = 'l';
EOF
    echo "Configured needrestart to list-only (no service restarts)."
fi

# Run a sudo command every minute to ensure script execution without user interaction
./install_scripts/start_sudo_refresh.sh
trap '"$SCRIPT_DIR/install_scripts/stop_sudo_refresh.sh" 2>/dev/null || true' EXIT

# Get the start timestamp in seconds
INSTALL_START_TIME=$(date +%s)

sudo rm -rf logs/

# Detect if systemctl is available
USE_SYSTEMCTL=false
if command -v systemctl >/dev/null 2>&1; then
    if [ "$(cat /proc/1/comm 2>/dev/null)" = "systemd" ]; then
        OUTPUT="$(systemctl 2>&1 || true)"
        if echo "$OUTPUT" | grep -qiE 'not supported|System has not been booted with systemd'; then
            echo "Detected systemctl is not supported. Using background processes instead."
        elif systemctl list-units >/dev/null 2>&1 || systemctl is-system-running --quiet >/dev/null 2>&1; then
            USE_SYSTEMCTL=true
        fi
    fi
fi

# Prevent the unattended-upgrades service from creating dpkg locks that would error the script
if [[ "$USE_SYSTEMCTL" == "true" ]]; then
    if systemctl is-active --quiet unattended-upgrades; then
        sudo systemctl stop unattended-upgrades &>/dev/null && echo "Successfully stopped unattended-upgrades service."
        sudo systemctl disable unattended-upgrades &>/dev/null && echo "Successfully disabled unattended-upgrades service."
    fi
    if systemctl is-active --quiet apt-daily.timer; then
        sudo systemctl stop apt-daily.timer &>/dev/null && echo "Successfully stopped apt-daily.timer service."
        sudo systemctl disable apt-daily.timer &>/dev/null && echo "Successfully disabled apt-daily.timer service."
    fi
    if systemctl is-active --quiet apt-daily-upgrade.timer; then
        sudo systemctl stop apt-daily-upgrade.timer &>/dev/null && echo "Successfully stopped apt-daily-upgrade.timer service."
        sudo systemctl disable apt-daily-upgrade.timer &>/dev/null && echo "Successfully disabled apt-daily-upgrade.timer service."
    fi

    # Ensure time synchronization is enabled using chrony
    if ! dpkg -s chrony &>/dev/null; then
        echo "Chrony is not installed, installing..."
        sudo apt-get update
        sudo env $APTVARS apt-get install -y chrony || true
    fi
    if ! systemctl is-enabled --quiet chrony; then
        echo "Enabling Chrony service..."
        sudo systemctl enable chrony || true
    fi
    if ! systemctl is-active --quiet chrony; then
        echo "Starting Chrony service..."
        sudo systemctl start chrony || true
    fi
fi

# Instructions are from: https://lf-o-ran-sc.atlassian.net/wiki/spaces/RICNR/pages/929792370/Release+N+-+Run+in+Kubernetes
if [ ! -d dep ]; then
    echo
    echo "Cloning Non-RT RIC dependencies..."
    ./install_scripts/git_clone.sh https://gerrit.o-ran-sc.org/r/it/dep.git --https
    cd dep # Ensure that the components are cloned
    git restore --source=HEAD :/
    cd ..
fi

cd "$SCRIPT_DIR/dep"
git submodule update --init --depth 1 -- smo-install/onap_oom
cd "$SCRIPT_DIR"
./install_scripts/apply_patches.sh

# Force Policy Management Service to load latest configuration on startup
if [ -f dep/smo-install/oran_oom/policymanagementservice/templates/statefulset.yaml ]; then
    # This removes the "if [ ! -f $FILE ]" check so the config is always copied
    sed -i 's/if \[ ! -f \$FILE \]; then//' dep/smo-install/oran_oom/policymanagementservice/templates/statefulset.yaml
    sed -i 's/fi;//' dep/smo-install/oran_oom/policymanagementservice/templates/statefulset.yaml
fi

if [ ! -d "rappmanager" ]; then
    cd "$SCRIPT_DIR"
    ./install_scripts/git_clone.sh https://gerrit.o-ran-sc.org/r/nonrtric/plt/rappmanager.git rappmanager --https
fi

cd "$SCRIPT_DIR/dep/"

if [ ! -d ranpm ] || [ -z "$(ls -A ranpm)" ]; then
    [ -d ranpm ] && rm -rf ranpm # Remove the directory if it is empty
    echo
    echo "Cloning selected release of dep/ranpm..."
    ./../install_scripts/git_clone.sh https://gerrit.o-ran-sc.org/r/nonrtric/plt/ranpm.git ranpm --https
fi
if [ ! -d ric-dep ] || [ -z "$(ls -A ric-dep)" ]; then
    [ -d ric-dep ] && rm -rf ric-dep # Remove the directory if it is empty
    echo
    echo "Cloning selected release of dep/ric-dep..."
    ./../install_scripts/git_clone.sh https://gerrit.o-ran-sc.org/r/ric-plt/ric-dep.git ric-dep --https
fi
if [ ! -d smo-install/multicloud-k8s ] || [ -z "$(ls -A smo-install/multicloud-k8s)" ]; then
    [ -d smo-install/multicloud-k8s ] && rm -rf smo-install/multicloud-k8s # Remove the directory if it is empty
    echo
    echo "Cloning dep/smo-install/multicloud-k8s..."
    ./../install_scripts/git_clone.sh https://github.com/onap/multicloud-k8s.git smo-install/multicloud-k8s
fi
echo
echo "Installing Docker, Kubernetes, and Helm..."
# Determine if Kubernetes should be reset
SHOULD_RESET_KUBE=false
if ! helm version &>/dev/null; then
    SHOULD_RESET_KUBE=true
fi
echo "Checking if any of the kube-system pods are not running..."
if [ "$SHOULD_RESET_KUBE" = false ]; then
    POD_NAMES=("coredns" "etcd" "kube-apiserver" "kube-controller" "kube-proxy" "kube-scheduler")
    ALL_PODS=$(kubectl get pods -n kube-system --no-headers 2>/dev/null) || true
    for POD_NAME in "${POD_NAMES[@]}"; do
        # Check for at least one pod with the part of the name matching and in 'RUNNING' or 'COMPLETED' status
        if ! echo "$ALL_PODS" | grep -e "$POD_NAME" | awk '{print $3}' | grep -q -e "Running" -e "Completed"; then
            SHOULD_RESET_KUBE=true
            echo "    $POD_NAME is not running."
        else
            echo "    $POD_NAME is running."
        fi
    done
fi

cd "$SCRIPT_DIR/dep/"
if [ "$SHOULD_RESET_KUBE" = false ]; then
    echo "All kube-system pods are already running, skipping."
    echo
else
    echo "At least one kube-system pod is not running, resetting Kubernetes..."

    # Download ric-dep from gerrit
    if [ ! -f "ric-dep/bin/install_k8s_and_helm.sh" ]; then
        sudo rm -rf ric-dep
        ./../install_scripts/git_clone.sh https://gerrit.o-ran-sc.org/r/ric-plt/ric-dep.git ric-dep --https
    fi
    cd ric-dep
    git show "HEAD:bin/install_k8s_and_helm.sh" >"$SCRIPT_DIR/install_patch_files/dep/ric-dep/bin/install_k8s_and_helm.sh.previous"
    if [ -e bin/install_k8s_and_helm.sh ] && [ ! -w bin/install_k8s_and_helm.sh ]; then
        sudo chown "${SUDO_USER:-$USER}" bin/install_k8s_and_helm.sh
    fi
    cp "$SCRIPT_DIR/install_patch_files/dep/ric-dep/bin/install_k8s_and_helm.sh" bin/install_k8s_and_helm.sh
    cp "$SCRIPT_DIR/install_patch_files/dep/ric-dep/bin/install_k8s_and_helm.sh.previous" bin/install_k8s_and_helm.sh.previous

    if ! git apply --reverse --check --ignore-whitespace "$SCRIPT_DIR/../Near-Real-Time-RIC/install_patch_files/ric-dep/bin/install_common_templates_to_helm.sh.patch" 2>/dev/null; then
        git apply --verbose --ignore-whitespace "$SCRIPT_DIR/../Near-Real-Time-RIC/install_patch_files/ric-dep/bin/install_common_templates_to_helm.sh.patch"
    fi
    git show HEAD:bin/install_common_templates_to_helm.sh >"$SCRIPT_DIR/install_patch_files/dep/ric-dep/bin/install_common_templates_to_helm.sh.previous"

    cd "$SCRIPT_DIR/dep/ric-dep/bin/"

    # Remove any expired keys from apt-get update
    sudo "$SCRIPT_DIR/install_scripts/./remove_expired_apt_keys.sh"

    # Increase the file descriptor limits of the system
    sudo "$SCRIPT_DIR/install_scripts/./set_file_descriptor_limits.sh"

    if ! command -v ip &>/dev/null; then
        echo "Package \"iproute2\" not found, installing..."
        sudo env $APTVARS apt-get install -y iproute2
    fi

    if ! ./install_k8s_and_helm.sh; then
        echo "An error occurred when running $(pwd)/install_k8s_and_helm.sh."
        exit 1
    fi
    sudo systemctl start kubelet
fi

echo
echo "Installing k9s..."
if ! sudo "$SCRIPT_DIR/install_scripts/install_k9s.sh"; then
    echo "Could not install k9s at the moment, skipping."
fi

if [ "$SHOULD_RESET_KUBE" = true ]; then
    echo
    echo
    echo "Installing Helm Chart and Museum..."
    cd "$SCRIPT_DIR/dep/ric-dep/bin/"
    sudo ./install_common_templates_to_helm.sh
fi
sudo systemctl start kubelet

cd "$SCRIPT_DIR"

# Check if istioctl exists and repair a broken or non-executable installation
if command -v istioctl &>/dev/null; then
    ISTIOCTL_PATH=$(command -v istioctl)
    if [ ! -e "$ISTIOCTL_PATH" ]; then
        sudo rm "$ISTIOCTL_PATH"
        hash -d istioctl 2>/dev/null || true
    elif [ ! -x "$ISTIOCTL_PATH" ]; then
        sudo chmod 755 "$ISTIOCTL_PATH"
    fi
fi
if ! command -v istioctl &>/dev/null; then
    echo "Downloading and Installing Istio..."
    mkdir -p istio
    cd istio
    ISTIO_DIR=$(find . -maxdepth 1 -type d -name "istio-*" | sort -V | tail -n1)
    if [ -z "$ISTIO_DIR" ]; then
        echo "Downloading Istio..."
        curl -L https://istio.io/downloadIstio | ISTIO_VERSION=$(curl -sL https://api.github.com/repos/istio/istio/releases/latest | grep -Po '"tag_name": "\K.*?(?=")') sh -
        ISTIO_DIR=$(find . -maxdepth 1 -type d -name "istio-*" | sort -V | tail -n1)
    fi
    if [ -d "$ISTIO_DIR" ]; then
        cd "$ISTIO_DIR"
    else
        echo "The Istio directory was not found."
        exit 1
    fi
    if [ -f bin/istioctl ]; then
        sudo chmod 755 bin/istioctl
        sudo rm -f /usr/local/bin/istioctl
        sudo ln -sf "$(pwd)/bin/istioctl" /usr/local/bin/istioctl
        echo "Successfully installed Istio."
    else
        echo "Binary for istioctl not found."
        exit 1
    fi
    cd "$SCRIPT_DIR"
fi

if ! kubectl get pods -n istio-system | grep -q 'istiod-'; then
    if kubectl taint nodes --all node-role.kubernetes.io/control-plane- &>/dev/null; then
        echo "Successfully removed taint from control-plane."
    fi
    if kubectl taint nodes --all node-role.kubernetes.io/master- &>/dev/null; then
        echo "Successfully removed taint removed from master."
    fi
    echo "Installing Istio to the cluster..."
    istioctl install -y
fi

if ! kubectl get namespace nonrtric &>/dev/null; then
    echo "Creating namespace nonrtric..."
    kubectl create namespace nonrtric
fi

# Enable Istio sidecar injection on the namespace
kubectl label namespace nonrtric istio-injection=enabled --overwrite

# Kong's HTTP admin port bypasses the inbound Istio proxy.
kubectl apply -f - <<'EOF'
apiVersion: networking.istio.io/v1
kind: DestinationRule
metadata:
  name: servicemanager-kong-admin
  namespace: nonrtric
spec:
  host: oran-nonrtric-kong-admin.nonrtric.svc.cluster.local
  workloadSelector:
    matchLabels:
      app.kubernetes.io/instance: oran-nonrtric
      app.kubernetes.io/name: servicemanager
  trafficPolicy:
    portLevelSettings:
    - port:
        number: 8001
      tls:
        mode: DISABLE
EOF

cd "$SCRIPT_DIR"

sudo ./install_scripts/install_docker.sh

# Stop the refresher before exec replaces this shell
"$SCRIPT_DIR/install_scripts/stop_sudo_refresh.sh" >/dev/null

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
"$SCRIPT_DIR/install_scripts/start_sudo_refresh.sh"

# Ensure docker is configured properly
sudo ./install_scripts/enable_docker_build_kit.sh
case "$(uname -m)" in
aarch64 | arm64)
    "$SCRIPT_DIR/../Near-Real-Time-RIC/install_scripts/ensure_amd64_emulation.sh"
    ;;
esac
if ! command -v docker-compose &>/dev/null; then
    ./install_scripts/install_docker_compose.sh
fi

if ! command -v jq >/dev/null 2>&1; then
    echo "Installing jq to process JSON files..."
    sudo env $APTVARS apt-get install -y jq
fi

if ! command -v envsubst &>/dev/null; then
    echo "Installing envsubst..."
    # Code from (https://github.com/a8m/envsubst):
    curl -L https://github.com/a8m/envsubst/releases/download/v1.2.0/envsubst-$(uname -s)-$(uname -m) -o envsubst
    chmod +x envsubst
    sudo mv envsubst /usr/local/bin
fi

if ! command -v keytool &>/dev/null; then
    echo "Installing openjdk-11-jre-headless..."
    sudo add-apt-repository -y ppa:openjdk-r/ppa
    sudo apt-get update
    sudo env $APTVARS apt-get install -y openjdk-11-jre-headless
fi

echo
echo "Checking Non-RT RIC and SMO components..."

nonrtric_releases_deployed() {
    local RELEASES
    RELEASES=$(helm list -A --deployed -o json) || return 1
    jq -e '
        any(.[]; .namespace == "nonrtric" and .name == "oran-nonrtric") and
        any(.[]; .namespace == "smo" and .name == "oran-smo")
    ' >/dev/null <<<"$RELEASES"
}

SHOULD_RESET_NONRTRIC=false
if ! nonrtric_releases_deployed; then
    SHOULD_RESET_NONRTRIC=true
else
    for NAMESPACE in nonrtric smo; do
        if ! COMPONENTS=$(kubectl get deployments,statefulsets -n "$NAMESPACE" -o json) || ! jq -e '
            .items | length > 0 and all(.[];
                (.status.observedGeneration // 0) >= .metadata.generation and
                (.status.updatedReplicas // 0) == (.spec.replicas // 1) and
                (.status.readyReplicas // 0) == (.spec.replicas // 1))
        ' >/dev/null <<<"$COMPONENTS"; then
            SHOULD_RESET_NONRTRIC=true
            break
        fi
    done
fi

if [ "$SHOULD_RESET_NONRTRIC" = false ]; then
    echo "Non-RT RIC and SMO Deployments and StatefulSets are ready."
    echo
else
    echo "Installing Non-RT RIC and SMO components..."
    cd "$SCRIPT_DIR"

    echo "Revising the YAML file for the Non-RT RIC pods..."
    RIC_YAML_FILE_PATH="dep/smo-install/helm-override/default/oran-override.yaml"
    sudo chown "${SUDO_USER:-$USER}" "$RIC_YAML_FILE_PATH"
    sudo "$SCRIPT_DIR/install_scripts/revise_example_recipe_yaml.sh" "$RIC_YAML_FILE_PATH"

    # Strimzi needs environment variable STRIMZI_KUBERNETES_VERSION to be set
    KUBE_VERSION_MAJOR="$(kubectl version -o json | jq -r '.serverVersion.major')"
    KUBE_VERSION_MINOR="$(kubectl version -o json | jq -r '.serverVersion.minor' | tr -d '+')"
    echo "Configuring Strimzi to use Kubernetes version ${KUBE_VERSION_MAJOR}.${KUBE_VERSION_MINOR}..."
    INSTALL_ONAP_SCRIPT="dep/smo-install/scripts/sub-scripts/install-onap.sh"
    if [ ! -f "$INSTALL_ONAP_SCRIPT" ]; then
        echo "ERROR: $INSTALL_ONAP_SCRIPT not found."
        exit 1
    fi
    git -C "$(dirname "$INSTALL_ONAP_SCRIPT")" restore "$(basename "$INSTALL_ONAP_SCRIPT")" || true
    sed -i "s|--namespace strimzi-system|--namespace strimzi-system --set extraEnvs[0].name=STRIMZI_KUBERNETES_VERSION --set-string extraEnvs[0].value=\"major=${KUBE_VERSION_MAJOR}\\\\,minor=${KUBE_VERSION_MINOR}\"|g" "$INSTALL_ONAP_SCRIPT"

    echo "Deploying Non-RT RIC pods..."
    ./dep/smo-install/scripts/layer-0/0-setup-charts-museum.sh
    ./dep/smo-install/scripts/layer-0/0-setup-helm3.sh
    ./dep/smo-install/scripts/layer-1/1-build-all-charts.sh
    ./dep/smo-install/scripts/layer-2/2-install-oran.sh default dev

    if ! nonrtric_releases_deployed; then
        echo "ERROR: The Non-RT RIC and SMO Helm releases did not deploy successfully." >&2
        exit 1
    fi
    echo "Non-RT RIC and SMO Helm releases are deployed."
fi

cd "$SCRIPT_DIR"
sudo ./install_scripts/wait_for_kubectl.sh
kubectl get pods -A || true
echo
echo "Attempting to remove any remaining taints from control-plane/master..."
# Remaining taints prevent the RIC components from initializing
# Check for remaining taints with: kubectl describe nodes | grep Taints
if kubectl taint nodes --all node-role.kubernetes.io/control-plane- &>/dev/null; then
    echo "Successfully removed taint from control-plane."
fi
if kubectl taint nodes --all node-role.kubernetes.io/master- &>/dev/null; then
    echo "Successfully removed taint removed from master."
fi

echo
echo "Waiting for Non-RT RIC pods..."
sudo ./install_scripts/wait_for_nonrtric_pods.sh

cd "$SCRIPT_DIR"

echo
echo "Installing and running the control panel..."
./run_control_panel.sh

echo
echo "Ensuring the Non-RT RIC pods are still ready..."
sudo ./install_scripts/wait_for_nonrtric_pods.sh

echo
echo "Generating sample rApps..."
./install_scripts/generate_sample_rapps.sh

echo
echo "Testing the Non-RT RIC functionality..."
if ! ./run_tests.sh; then
    echo "Some of the Non-RT RIC tests failed. Waiting for pods, then retrying..."
    sleep 30
    sudo ./install_scripts/wait_for_nonrtric_pods.sh
    ./run_tests.sh
else
    echo "Successfully passed the tests; the Non-RT RIC is functional."
fi
echo

# Stop the sudo timeout refresher, it is no longer necessary to run
./install_scripts/stop_sudo_refresh.sh

# Calculate how long the script took to run
INSTALL_END_TIME=$(date +%s)
if [ -n "$INSTALL_START_TIME" ]; then
    DURATION=$((INSTALL_END_TIME - INSTALL_START_TIME))
    DURATION_MINUTES=$(echo "scale=5; $DURATION/ 60" | bc)
    echo "The RIC installation process took $DURATION_MINUTES minutes to complete."
    mkdir -p logs
    echo "$DURATION_MINUTES minutes" >>install_time.txt
fi

stty sane || true
echo
echo
echo "################################################################################"
echo "# Successfully installed the Non-Real-Time RAN Intelligent Controller          #"
echo "################################################################################"

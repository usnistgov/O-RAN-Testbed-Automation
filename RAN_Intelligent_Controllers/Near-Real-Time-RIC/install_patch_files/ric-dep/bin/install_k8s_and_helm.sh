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

# Echo every command as it is ran
set -x

RESET_IPTABLES=false

usage() {
    echo "Usage: $0 [ -k <k8s version> -d <docker version> -e <helm version> -c <cni-version> --no-sctp-support ]" 1>&2
    echo "Options:" 1>&2
    echo " -k <k8s version>     Kubernetes version" 1>&2
    echo " -c <cni version>     Kubernetes CNI version" 1>&2
    echo " -d <docker version>  Docker version" 1>&2
    echo " -e <helm version>    Helm version" 1>&2
    exit 1
}

INTERFACE=$(ip route | grep default | awk '{print $5}' | head -n 1)
IP_ADDRESS=$(ip addr show $INTERFACE | grep 'inet ' | awk '{print $2}' | cut -d/ -f1)
HOSTNAME=$(hostname)

get_latest_package_version() {
    PACKAGE_NAME=$1
    VERSION_PREFIX=$2
    # Fetch the version including the patch number (e.g., 20.10.21-0ubuntu4)
    LATEST_VERSION=$(apt-cache madison $PACKAGE_NAME | grep "$VERSION_PREFIX" | head -1 | awk '{print $3}')
    echo $LATEST_VERSION
}

remove_version_suffix() {
    FULL_VERSION=$1
    # Strip off the suffix after the dash, e.g., 1.28.14-2.1 --> 1.28.14
    VERSION_WITHOUT_SUFFIX=$(echo $FULL_VERSION | cut -d'-' -f1)
    echo $VERSION_WITHOUT_SUFFIX
}

# Function to wait for pods to be in a running state
wait_for_pods_running() {
    local EXPECTED_COUNT="$1"
    local NAMESPACE="${2-all-namespaces}"
    local KEYWORD="${3-Running}"
    local ACTUAL_COUNT

    if [ "$NAMESPACE" == "all-namespaces" ]; then
        cmd="kubectl get pods -A"
    else
        cmd="kubectl get pods -n $NAMESPACE"
    fi

    echo "Initiating wait for $EXPECTED_COUNT pods to be in '$KEYWORD' state in namespace '$NAMESPACE'."

    while true; do
        ACTUAL_COUNT=$($cmd | grep -E "$KEYWORD" | wc -l 2>/dev/null)
        local CMD_STATUS=$?

        if [ "$CMD_STATUS" -ne 0 ]; then
            echo "Failed to execute kubectl command, retrying..."
            sleep 5
            continue
        fi

        echo "Currently, $ACTUAL_COUNT/$EXPECTED_COUNT pods are in the desired state in namespace $NAMESPACE."

        if [[ "$ACTUAL_COUNT" -ge "$EXPECTED_COUNT" ]]; then
            echo "Required pod count reached in namespace '$NAMESPACE'."
            break
        fi

        sleep 5
    done
}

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

# -----------------------------------------------------------------------------
# Installation of prerequisites
# -----------------------------------------------------------------------------
sudo mkdir -p /etc/apt/apt.conf.d
echo "APT::Acquire::Retries \"3\";" | sudo tee /etc/apt/apt.conf.d/80-retries >/dev/null
APTVARS="NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive"

# Wait for dpkg lock to be released by directly checking in the loop
until sudo dpkg --configure -a >/dev/null 2>&1; do
    echo "Waiting for other software managers to release the dpkg lock..."
    sleep 5
done

echo "Installing prerequisites..."
sudo apt-get update || true
sudo env $APTVARS apt-get install -y curl wget gnupg2 software-properties-common lsb-release net-tools iproute2 iputils-ping
sudo env $APTVARS apt-get install -y kmod
sudo env $APTVARS apt-get install -y gawk sed
sudo env $APTVARS apt-get install -y iptables
sudo env $APTVARS apt-get install -y ipvsadm
sudo env $APTVARS apt-get install -y socat
sudo env $APTVARS apt-get install -y libsctp1 lksctp-tools
sudo env $APTVARS apt-get install -y jq netcat-openbsd make ipset moreutils

# Previous versions from original script (HELMV 3.14.X causes continuous APIServer crashing on Ubuntu 22):
# KUBEV="1.28" #.11"
# KUBECNIV="0.7" #.5"
# HELMV="3.14" #.4"
# DOCKERV="20.10" #.21"

# The version will be dynamically completed rather than hardcoding in the version
KUBEV="1.33"
KUBECNIV="1.6"
HELMV="3.20"
FLANNELV="0.28.5"

# Fetch the Ubuntu release version regardless of the derivative distro
if [ -f /etc/upstream-release/lsb-release ]; then
    UBUNTU_RELEASE=$(cat /etc/upstream-release/lsb-release | grep 'DISTRIB_RELEASE' | sed 's/.*=\s*//')
else
    UBUNTU_RELEASE=$(lsb_release -sr)
fi

USE_DOCKER_CE=1
if [ "$USE_SYSTEMCTL" = "false" ]; then
    USE_DOCKER_CE=0
fi
if [ "$USE_DOCKER_CE" -eq 0 ]; then # Use docker.io
    DOCKERV="29.1"

    # Select a compatible Docker version for Ubuntu 20.* and 26.04
    if [[ ${UBUNTU_RELEASE} == 20.* ]]; then
        DOCKERV="26.1"
    elif [[ ${UBUNTU_RELEASE} == 26.04 ]]; then
        DOCKERV="29."
    fi

else # Use docker-ce
    DOCKERV="29.5"

    # Select a compatible Docker version for Ubuntu 20.* and 26.04
    if [[ ${UBUNTU_RELEASE} == 20.* ]]; then
        DOCKERV="28.1"
    elif [[ ${UBUNTU_RELEASE} == 26.04 ]]; then
        DOCKERV="29."
    fi

    UBUNTU_CODENAME=$(grep -oP '^UBUNTU_CODENAME=\K.*' /etc/os-release 2>/dev/null)
    # If not found, try to extract VERSION_CODENAME as a fallback
    if [[ -z "$UBUNTU_CODENAME" ]]; then
        UBUNTU_CODENAME=$(grep -oP '^VERSION_CODENAME=\K.*' /etc/os-release 2>/dev/null)
    fi
    # Check if UBUNTU_CODENAME is still empty
    if [[ -z "$UBUNTU_CODENAME" ]]; then
        echo "ERROR: Ubuntu codename not found in /etc/os-release."
        exit 1
    fi

    # Code from (https://docs.docker.com/engine/install/ubuntu/#install-using-the-repository):
    sudo apt-get update
    sudo env $APTVARS apt-get install -y curl gnupg ca-certificates
    sudo install -m 0755 -d /etc/apt/keyrings
    sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
    sudo chmod a+r /etc/apt/keyrings/docker.asc
    # Add the repository to apt sources:
    echo \
        "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu \
    $(. /etc/os-release && echo "${UBUNTU_CODENAME}") stable" |
        sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
    sudo apt-get update
fi

# Parsing command-line options
while [[ "$#" -gt 0 ]]; do
    case "$1" in
    -k)
        KUBEV="$2"
        shift
        ;;
    -d)
        DOCKERV="$2"
        shift
        ;;
    -e)
        HELMV="$2"
        shift
        ;;
    -c)
        KUBECNIV="$2"
        shift
        ;;
    *) usage ;;
    esac
    shift
done

if [[ ${HELMV} == 2.* ]]; then
    echo "helm 2 ("${HELMV}") not supported anymore"
    exit -1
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

# Update /etc/hosts to include the user's IP address
# Check if the IP address and hostname are not empty
if [ -z "$IP_ADDRESS" ] || [ -z "$HOSTNAME" ]; then
    echo "ERROR: IP address or hostname is empty. Exiting script."
    exit 1
fi
# Remove existing entries for the hostname from /etc/hosts
sudo sed -i "/$HOSTNAME/d" /etc/hosts || true
# Add the new entry to /etc/hosts
echo "$IP_ADDRESS $HOSTNAME" | sudo tee -a /etc/hosts || true

echo "### Docker version  = "${DOCKERV}
echo "### k8s version     = "${KUBEV}
echo "### helm version    = "${HELMV}
echo "### k8s cni version = "${KUBECNIV}

echo
echo "Updating Kubernetes keyring..."
sudo mkdir -p /etc/apt/keyrings
sudo curl -fsSL "https://pkgs.k8s.io/core:/stable:/v${KUBEV}/deb/Release.key" | gpg --dearmor --yes | sudo tee /etc/apt/keyrings/kubernetes-apt-keyring.gpg >/dev/null
echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v${KUBEV}/deb/ /" | sudo tee /etc/apt/sources.list.d/kubernetes.list >/dev/null

echo
echo "Updating Helm keyring..."
sudo rm -f /etc/apt/sources.list.d/helm-stable-debian.list
sudo rm -f /etc/apt/keyrings/helm-apt-keyring.gpg
sudo install -d -m 0755 /usr/share/keyrings
curl -fsSL https://packages.buildkite.com/helm-linux/helm-debian/gpgkey | gpg --dearmor | sudo tee /usr/share/keyrings/helm.gpg >/dev/null
echo "deb [signed-by=/usr/share/keyrings/helm.gpg] https://packages.buildkite.com/helm-linux/helm-debian/any/ any main" | sudo tee /etc/apt/sources.list.d/helm-stable-debian.list >/dev/null

# If this errors you can remove Kubernetes with `sudo rm /etc/apt/sources.list.d/kubernetes.list` or remove Helm with `sudo rm /etc/apt/sources.list.d/helm-stable-debian.list`
sudo apt-get update

APTOPTS="--allow-downgrades --allow-change-held-packages --allow-unauthenticated --ignore-hold "

# Dynamically fetch the latest versions based on the available packages
if [ "$USE_DOCKER_CE" -eq 0 ]; then
    DOCKERVERSION=$(get_latest_package_version "docker.io" "${DOCKERV}")
else
    DOCKERVERSION=$(get_latest_package_version "docker-ce" "${DOCKERV}")
fi
KUBEVERSION=$(get_latest_package_version "kubeadm" "${KUBEV}")
CNIVERSION=$(get_latest_package_version "kubernetes-cni" "${KUBECNIV}")
HELMVERSION=$(get_latest_package_version "helm" "${HELMV}")

if [ -z "${DOCKERVERSION}" ]; then
    echo "No Docker version found, exiting..."
    exit 1
fi
if [ -z "${KUBEVERSION}" ]; then
    echo "No Kubernetes version found for prefix ${KUBEV}. Trying latest available version."
    KUBEVERSION=$(apt-cache madison kubeadm | head -1 | awk '{print $3}')
fi
if [ -z "${CNIVERSION}" ]; then
    echo "No Kubernetes CNI version found for prefix ${KUBECNIV}. Trying latest available version."
    CNIVERSION=$(apt-cache madison kubernetes-cni | head -1 | awk '{print $3}')
fi
if [ -z "${HELMVERSION}" ]; then
    echo "No Helm version found for prefix ${HELMV}. Trying latest available version."
    HELMVERSION=$(apt-cache madison helm | head -1 | awk '{print $3}')
fi

DOCKERVERSIONWITHOUTSUFFIX=$(remove_version_suffix "${DOCKERVERSION}")
KUBEVERSIONWITHOUTSUFFIX=$(remove_version_suffix "${KUBEVERSION}")
CNIVERSIONWITHOUTSUFFIX=$(remove_version_suffix "${CNIVERSION}")
HELMVERSIONWITHOUTSUFFIX=$(remove_version_suffix "${HELMVERSION}")

echo
echo
echo "Docker version: ${DOCKERVERSION}"
echo "Kubernetes version: ${KUBEVERSION}"
echo "Helm version: ${HELMVERSION}"
echo "Kubernetes CNI version: ${CNIVERSION}"
echo
echo "Docker version without suffix: ${DOCKERVERSIONWITHOUTSUFFIX}"
echo "Kubernetes version without suffix: ${KUBEVERSIONWITHOUTSUFFIX}"
echo "Helm version without suffix: ${HELMVERSIONWITHOUTSUFFIX}"
echo "Kubernetes CNI version without suffix: ${CNIVERSIONWITHOUTSUFFIX}"
echo
echo

# Set DNS servers
DNS_SERVERS=$(grep 'nameserver' /run/systemd/resolve/resolv.conf 2>/dev/null | awk '{print $2}' | jq -R . | jq -s . 2>/dev/null || echo '[]')
if [ -z "$(echo "$DNS_SERVERS" | jq '. | select(length > 0)')" ]; then
    echo "Could not find DNS servers in /run/systemd/resolve/resolv.conf, trying /etc/resolv.conf..."
    DNS_SERVERS=$(grep '^nameserver' /etc/resolv.conf 2>/dev/null | awk '{print $2}' | jq -R . | jq -s . 2>/dev/null || echo '[]')
fi
if [ -z "$(echo "$DNS_SERVERS" | jq '. | select(length > 0)')" ]; then
    echo "Could not find DNS servers in system resolv.conf files, defaulting to Google DNS..."
    DNS_SERVERS='["8.8.8.8", "8.8.4.4"]'
fi
echo "Using DNS servers: $DNS_SERVERS"
DNS_SERVER=$(echo $DNS_SERVERS | jq -r '.[0]')

# Check for internet connectivity
if ping -c 1 $DNS_SERVER &>/dev/null; then
    PUBLIC_IP=$(curl -s ifconfig.co)
else
    echo "No internet connectivity detected. Cannot retrieve public IP."
    PUBLIC_IP="0.0.0.0"
fi

sudo rm -rf /opt/config
sudo mkdir -p /opt/config
sudo chown "${SUDO_USER:-$USER}" /opt/config
sudo chmod 755 /opt/config
echo "$DOCKERVERSIONWITHOUTSUFFIX" >/opt/config/docker_version.txt
echo "$KUBEVERSIONWITHOUTSUFFIX" >/opt/config/k8s_version.txt
echo "$CNIVERSIONWITHOUTSUFFIX" >/opt/config/k8s_cni_version.txt
echo "$HELMVERSIONWITHOUTSUFFIX" >/opt/config/helm_version.txt
echo "$IP_ADDRESS" >/opt/config/host_private_ip_addr.txt
echo "$PUBLIC_IP" >/opt/config/k8s_mst_floating_ip_addr.txt
echo "$HOSTNAME" >/opt/config/k8s_mst_private_ip_addr.txt
echo "__mtu__" >/opt/config/mtu.txt
echo "__cinder_volume_id__" >/opt/config/cinder_volume_id.txt
echo "$HOSTNAME" >/opt/config/stack_name.txt

ISAUX='false'
if [[ $(cat /opt/config/stack_name.txt) == *aux* ]]; then
    ISAUX='true'
fi

# Load necessary kernel modules
sudo modprobe overlay || true
sudo modprobe br_netfilter || true

# Load IP Virtual Server (IPVS) modules
sudo modprobe ip_vs || true
sudo modprobe ip_vs_rr || true
sudo modprobe ip_vs_wrr || true
sudo modprobe ip_vs_sh || true

# Load SCTP module
sudo modprobe --ignore-install sctp || true
if modprobe -c | grep -qE '^install[[:space:]]+sctp[[:space:]]+'; then
    echo "NOTE: SCTP has an install override. Used --ignore-install."
fi

# Get the kernel major version
KERNEL_VERSION="$(uname -r | cut -d'-' -f1)"
MAJOR_VERSION="$(echo "$KERNEL_VERSION" | cut -d'.' -f1)"

# Conditional loading of connection tracking modules based on kernel version
if [ "$MAJOR_VERSION" -lt 5 ]; then
    # For older kernels (before version 5), load IPv4 and IPv6 specific modules
    sudo modprobe nf_conntrack_ipv4 || true
    sudo modprobe nf_conntrack_ipv6 || true
    sudo modprobe nf_conntrack_proto_sctp || true
else
    # For newer kernels (version 5 and later), use the unified nf_conntrack module
    sudo modprobe nf_conntrack || true
    if modinfo -F filename nf_conntrack_sctp >/dev/null 2>&1; then
        if ! modinfo -F filename nf_conntrack_sctp 2>/dev/null | grep -q '(builtin)'; then
            sudo modprobe nf_conntrack_sctp || true
        else
            echo "NOTE: nf_conntrack_sctp is built into this kernel. Skipping modprobe."
        fi
    else
        echo "NOTE: nf_conntrack_sctp module not present. Feature may be built-in or not provided."
    fi
fi

# Ensure modules are loaded on boot
cat <<EOF | sudo tee /etc/modules-load.d/k8s.conf
overlay
br_netfilter
ip_vs
ip_vs_rr
ip_vs_wrr
ip_vs_sh
sctp
EOF

# Add connection tracking modules to /etc/modules-load.d/k8s.conf based on kernel version
if [ "$MAJOR_VERSION" -lt 5 ]; then
    cat <<EOF | sudo tee -a /etc/modules-load.d/k8s.conf
nf_conntrack_ipv4
nf_conntrack_ipv6
nf_conntrack_proto_sctp
EOF
else
    echo "nf_conntrack" | sudo tee -a /etc/modules-load.d/k8s.conf
fi

# Set required sysctl parameters
cat <<EOF | sudo tee /etc/sysctl.d/k8s.conf
net.bridge.bridge-nf-call-ip6tables = 1
net.bridge.bridge-nf-call-iptables = 1
net.ipv4.ip_forward = 1
EOF

cat <<EOF | sudo tee /etc/sysctl.d/ipvs.conf
net.ipv4.ip_forward = 1
net.ipv4.conf.all.forwarding = 1
net.ipv6.conf.all.forwarding = 1
net.ipv4.conf.all.rp_filter = 0
net.ipv4.conf.default.rp_filter = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0
net.ipv4.conf.all.arp_ignore = 1
net.ipv4.conf.default.arp_ignore = 1
net.ipv4.conf.all.arp_announce = 2
net.ipv4.conf.default.arp_announce = 2
EOF

sudo sysctl --system
# Ensure /sys/fs/cgroup is mounted (for cgroup v2 systems)
if ! mount | grep -q '/sys/fs/cgroup'; then
    echo "Mounting /sys/fs/cgroup..."
    sudo mount -t tmpfs cgroup_root /sys/fs/cgroup || true
fi

# Kubelet does not support swap. Disable traditional swap entries in /etc/fstab:
echo "Checking for traditional swap in /etc/fstab..."
SWAPFILES=$(grep swap /etc/fstab | sed '/^[ \t]*#/ d' | sed 's/[\t ]/ /g' | tr -s " " | cut -f1 -d' ')
if [ ! -z "$SWAPFILES" ]; then
    for SWAPFILE in $SWAPFILES; do
        if [ ! -z "$SWAPFILE" ]; then
            echo "Disabling swap file $SWAPFILE"
            if [[ $SWAPFILE == UUID* ]]; then
                UUID=$(echo "$SWAPFILE" | cut -f2 -d'=')
                sudo swapoff -U "$UUID"
            else
                sudo swapoff "$SWAPFILE"
            fi
            sudo sed -i "\%$SWAPFILE%d" /etc/fstab
        fi
    done
else
    echo "No traditional swap entries found in /etc/fstab."
fi
# Disable zram swap
echo "Checking for zram swap devices..."
ZRAM_DEVICES=$(sudo swapon --show=NAME,TYPE | grep partition | grep zram | cut -d' ' -f1)
if [ ! -z "$ZRAM_DEVICES" ]; then
    for ZRAM in $ZRAM_DEVICES; do
        # Handle case where device path might already include '/dev/'
        ZRAM_DEVICE_PATH=$(echo "$ZRAM" | grep -q "^/dev/" && echo "$ZRAM" || echo "/dev/$ZRAM")
        echo "Disabling zram device $ZRAM_DEVICE_PATH"
        sudo swapoff "$ZRAM_DEVICE_PATH"
    done
    # Disable zram services if they exist
    if [ "$USE_SYSTEMCTL" = true ]; then
        systemctl list-units --type=service | grep zram | cut -d' ' -f1 | while read -r SERVICE; do
            echo "Disabling zram service $SERVICE"
            sudo systemctl disable --now "$SERVICE"
        done
    fi
else
    echo "No zram devices currently active."
fi

echo "Verifying swap is disabled..."
if sudo swapon --show | grep -q 'swap'; then
    echo "WARNING: Swap is still active."
    sudo swapon --show
    echo "Forcibly disabling all swap..."
    sudo swapoff -a || echo "Failed to disable swap with swapoff -a"
    sudo rm -f /swap.img || echo "Failed to remove /swap.img"
    sleep 2
    if sudo swapon --show | grep -q 'swap'; then
        echo "ERROR: Swap could not be disabled."
    else
        echo "All swap has been successfully disabled."
    fi
else
    echo "All swap has been successfully disabled."
fi

# -----------------------------------------------------------------------------
# Docker uninstallation then clean installation
# -----------------------------------------------------------------------------

echo
echo
echo "Stopping and removing existing Docker installations, then installing Docker $DOCKERVERSION..."
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    if [ -n "$(docker ps -q 2>/dev/null)" ]; then # Graceful attempt first
        docker stop $(docker ps -q) || true
    fi
    if [ -n "$(docker ps -aq 2>/dev/null)" ]; then
        docker rm -f $(docker ps -aq) || true
    fi
    docker network prune -f || true
    docker volume prune -f || true
fi
if [ "$USE_SYSTEMCTL" = true ]; then
    if sudo systemctl is-active --quiet docker.socket; then
        sudo systemctl stop docker.socket
    fi
    if sudo systemctl is-active --quiet docker.service; then
        sudo systemctl stop docker.service
    fi
    if sudo systemctl is-active --quiet docker; then
        sudo systemctl stop docker
    fi
    if sudo systemctl is-active --quiet containerd.service; then
        sudo systemctl stop containerd.service
    fi
    if sudo systemctl is-enabled --quiet docker.socket; then
        sudo systemctl disable docker.socket
    fi
    if sudo systemctl is-enabled --quiet docker.service; then
        sudo systemctl disable docker.service
    fi
    if sudo systemctl is-enabled --quiet docker; then
        sudo systemctl disable docker
    fi
    if sudo systemctl is-enabled --quiet containerd.service; then
        sudo systemctl disable containerd.service
    fi
else
    if pgrep "dockerd" >/dev/null; then
        echo "Killing dockerd process..."
        sudo pkill -9 -f '^dockerd(\s|$)' 2>/dev/null || true
    fi
    if pgrep "containerd" >/dev/null; then
        echo "Killing containerd process..."
        sudo pkill -9 -f '^containerd(\s|$)' 2>/dev/null || true
    fi
    if pgrep -f '[c]ontainerd-shim' >/dev/null; then
        sudo pkill -9 -f '[c]ontainerd-shim' 2>/dev/null || true
    fi
    if pgrep -f '[d]ocker-proxy' >/dev/null; then
        sudo pkill -9 -f '[d]ocker-proxy' 2>/dev/null || true
    fi
    if pgrep -f '[r]unc' >/dev/null; then
        sudo pkill -9 -f '[r]unc' 2>/dev/null || true
    fi

    # If console breaks, reset it
    stty sane || true
fi

# Uninstall all possible Docker packages
sudo apt-get remove --purge -y --allow-change-held-packages \
    docker docker-engine docker-ce docker.io containerd runc \
    docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin \
    docker-ce-rootless-extras docker-scan-plugin || true

# Unmount Docker and containerd mount points
echo "Unmounting Docker and containerd mount points..."
# Unmount all mount points under /var/lib/docker and /var/lib/containerd starting at deepest paths
sudo awk '$5 ~ /^\/var\/lib\/docker/ || $5 ~ /^\/var\/lib\/containerd/ {print $5}' /proc/self/mountinfo | sort -r | xargs -r -n1 sudo umount -l 2>/dev/null || true
# Unmount common overlay and shm paths
sudo umount -l /var/lib/docker/overlay2/*/merged 2>/dev/null || true
sudo umount -l /var/lib/docker/containers/*/mounts/shm 2>/dev/null || true
sudo umount -l /var/lib/containerd/*/*/*/rootfs 2>/dev/null || true

# Remove Docker directories
sudo rm -rf /var/lib/docker /etc/docker /home/docker /var/lib/containerd

# # Remove Docker group and user from group
# if getent group docker >/dev/null; then
#     sudo groupdel docker
# fi
# if id -nG "$(id -un)" | grep -qw docker; then
#     sudo deluser "$(id -un)" docker
# fi

# Remove Docker binaries if present
if [ -f /usr/bin/docker ]; then
    echo "Removing /usr/bin/docker..."
    sudo rm -f /usr/bin/docker
fi
if [ -f /usr/local/bin/docker ]; then
    echo "Removing /usr/local/bin/docker..."
    sudo rm -f /usr/local/bin/docker
fi

# Clean up
sudo apt-get autoremove --purge -y

# Reset the shell's command hash table to recognize changes in available executables
hash -r

# Install Docker with the specified or latest available version
echo "Installing Docker..."
if ! command -v dockerd >/dev/null 2>&1 || ! command -v docker >/dev/null 2>&1; then
    if [ "$USE_DOCKER_CE" -eq 0 ]; then
        sudo env $APTVARS apt-get install -y $APTOPTS "docker.io=$DOCKERVERSION"
    else
        sudo env $APTVARS apt-get install -y $APTOPTS "docker-ce=$DOCKERVERSION"
    fi
fi
if ! command -v docker >/dev/null 2>&1 || [ ! -e /usr/bin/docker ]; then
    echo "Docker CLI not found. Attempting to reinstall..."
    if [ "$USE_DOCKER_CE" -eq 0 ]; then
        sudo env $APTVARS apt-get install --reinstall -y $APTOPTS "docker.io=$DOCKERVERSION"
    else
        sudo env $APTVARS apt-get install --reinstall -y $APTOPTS "docker-ce-cli=$DOCKERVERSION"
    fi
fi

# Configure Docker daemon
echo "Configuring Docker daemon..."
sudo mkdir -p /etc/docker

# Select storage driver (see https://docs.docker.com/engine/storage/drivers/select-storage-driver)
if [ "$USE_SYSTEMCTL" = true ]; then
    DRIVER="overlay2"
else
    DRIVER="vfs"
fi
if [ "$DRIVER" = "overlay2" ] && ! grep -qw overlay /proc/filesystems; then
    if ! sudo modprobe overlay >/dev/null 2>&1; then
        DRIVER="vfs"
    fi
fi
if [ "$DRIVER" = "overlay2" ]; then
    if ! sudo mkdir -p /var/lib/docker/test-overlay/upper /var/lib/docker/test-overlay/work /var/lib/docker/test-overlay/merged; then
        DRIVER="vfs"
    elif ! sudo mount -t overlay overlay -o lowerdir=/bin,upperdir=/var/lib/docker/test-overlay/upper,workdir=/var/lib/docker/test-overlay/work /var/lib/docker/test-overlay/merged 2>/dev/null; then
        DRIVER="vfs"
    else
        sudo umount /var/lib/docker/test-overlay/merged 2>/dev/null || true
    fi
    sudo rm -rf /var/lib/docker/test-overlay 2>/dev/null || true
fi

# Determine the cgroup driver
CGROUP_DRIVER="systemd"
if [ "$USE_SYSTEMCTL" != true ]; then
    CGROUP_DRIVER="cgroupfs"
fi
# Support overriding the cgroup driver from environment variable
if [ -n "${DOCKER_CGROUP_DRIVER:-}" ]; then
    CGROUP_DRIVER="${DOCKER_CGROUP_DRIVER}"
fi
sudo tee /etc/docker/daemon.json >/dev/null <<EOF
{
    "exec-opts": ["native.cgroupdriver=${CGROUP_DRIVER}"],
    "log-driver": "json-file",
    "log-opts": {
        "max-size": "100m"
    },
    "storage-driver": "${DRIVER}",
    "features": {
        "buildkit": true
    },
    "max-concurrent-downloads": 10,
    "dns": ${DNS_SERVERS}
}
EOF

# Validate Docker configuration (skip validation if dockerd does not support it)
if dockerd --help | grep --quiet -- "--validate"; then
    if ! sudo dockerd --config-file=/etc/docker/daemon.json --validate; then
        echo "Invalid Docker configuration detected."
        exit 1
    else
        echo "Docker configuration is valid."
    fi
else
    echo "Skipping Docker configuration validation (unsupported flag)."
fi

echo "Ensuring Docker group exists and add user to the group before starting Docker service..."
sudo groupadd -f docker
if [ -n "$SUDO_USER" ]; then
    sudo usermod -aG docker "${SUDO_USER:-root}"
else
    sudo usermod -aG docker "${USER:-root}"
fi

# Enable and attempt to start Docker service with retries
echo "Enabling and starting Docker service..."
if [ "$USE_SYSTEMCTL" = true ]; then
    sudo systemctl daemon-reload
    sudo systemctl enable docker
    ATTEMPT=0
    MAX_ATTEMPTS=5
    while [ $ATTEMPT -lt $MAX_ATTEMPTS ] && ! sudo systemctl restart docker; do
        echo "Docker failed to start. Attempt $((ATTEMPT + 1))/$MAX_ATTEMPTS..."
        echo "Checking service status..."
        sudo systemctl status docker.service | grep -A 2 "Active:" || true
        echo "Reviewing recent logs..."
        journalctl -xeu docker.service | tail -20 || true
        sleep 10
        ((++ATTEMPT))
    done

    if ! sudo systemctl is-active --quiet docker; then
        echo "Failed to start Docker after $MAX_ATTEMPTS attempts."
        exit 1
    else
        echo "Successfully started Docker."
    fi
else
    echo "Starting Docker process..."
    if ! command -v dockerd >/dev/null 2>&1 || ! command -v docker >/dev/null 2>&1; then
        echo "ERROR: Docker binaries not found in PATH."
        exit 1
    fi
    DOCKERD_LOG="/tmp/dockerd.log"
    # Stop running dockerd and containerd in background
    sudo pkill -x dockerd >/dev/null 2>&1 || true
    sudo pkill -x containerd >/dev/null 2>&1 || true
    sudo rm -f /var/run/docker.pid /var/run/docker.sock
    sudo mkdir -p /run /var/run
    sudo -v # Ensure sudo session is active
    sudo sh -c 'setsid dockerd --config-file=/etc/docker/daemon.json >>'"${DOCKERD_LOG}"' 2>&1 </dev/null &'
    # Wait for Docker to be ready
    for ATTEMPT in $(seq 1 60); do
        if sudo test -S /var/run/docker.sock && sudo docker version >/dev/null 2>&1; then
            break
        fi
        sleep 1
    done
    if ! (sudo test -S /var/run/docker.sock && sudo docker version >/dev/null 2>&1); then
        echo "Docker failed to start with configured options. Retrying with cgroupfs driver..."
        sudo pkill -x dockerd >/dev/null 2>&1 || true
        # Update daemon.json temporarily
        sudo cp /etc/docker/daemon.json /etc/docker/daemon.json.bak
        sudo sed -i 's/"native.cgroupdriver=systemd"/"native.cgroupdriver=cgroupfs"/' /etc/docker/daemon.json || true
        # If the above sed did not find the line, add it
        if ! grep -q 'native.cgroupdriver' /etc/docker/daemon.json; then
            sudo jq '. + {"exec-opts": ["native.cgroupdriver=cgroupfs"]}' /etc/docker/daemon.json.bak | sudo tee /etc/docker/daemon.json >/dev/null
        fi
        sudo -v # Ensure sudo session is active
        sudo sh -c 'setsid dockerd --config-file=/etc/docker/daemon.json >>'"${DOCKERD_LOG}"' 2>&1 </dev/null &'
        for ATTEMPT in $(seq 1 60); do
            if sudo test -S /var/run/docker.sock && sudo docker version >/dev/null 2>&1; then
                break
            fi
            sleep 1
        done
        if ! (sudo test -S /var/run/docker.sock && sudo docker version >/dev/null 2>&1); then
            # Restore the original daemon.json
            sudo mv /etc/docker/daemon.json.bak /etc/docker/daemon.json 2>/dev/null || true
            echo "ERROR: Docker daemon failed to start without systemd."
            tail -n 200 "${DOCKERD_LOG}" 2>/dev/null || true
            exit 1
        fi
    fi
    echo "Successfully started Docker."
fi

# -----------------------------------------------------------------------------
# Kubernetes uninstallation then clean installation
# -----------------------------------------------------------------------------

echo
echo
echo "Stopping and removing existing Kubernetes installations..."

# Stop and remove all Docker containers if Docker is installed
if command -v docker &>/dev/null; then
    echo "Stopping and removing existing Docker containers..."
    if [ "$(sudo docker ps -aq)" ]; then
        sudo docker stop $(sudo docker ps -aq) 2>/dev/null || true
        sudo docker rm $(sudo docker ps -aq) 2>/dev/null || true
    else
        echo "No Docker containers to stop or remove."
    fi
fi
if [ "$USE_SYSTEMCTL" = true ]; then
    if sudo systemctl is-active --quiet containerd; then
        echo "Stopping containerd..."
        sudo systemctl stop containerd
    fi
else
    if pgrep "containerd" >/dev/null; then
        echo "Killing containerd process..."
        sudo pkill -9 "containerd" || true
    fi
fi

# Stop, disable, and mask kubelet service if it's running
if [ "$USE_SYSTEMCTL" = true ]; then
    if sudo systemctl is-active --quiet kubelet; then
        echo "Stopping, disabling, and masking kubelet service..."
        sudo systemctl stop kubelet
        sudo systemctl disable kubelet
        sudo systemctl mask kubelet
        echo "kubelet service stopped, disabled, and masked."
    fi
else
    if pgrep "kubelet" >/dev/null; then
        echo "Killing kubelet process..."
        sudo pkill -9 "kubelet" || true
    fi
fi

# Reset Kubernetes using kubeadm if kubeadm is installed
if command -v kubeadm &>/dev/null; then
    echo "Unmounting /var/lib/kubelet mounts..."
    mount | grep '/var/lib/kubelet' | awk '{print $3}' | xargs -r sudo umount -f
    echo "Resetting Kubernetes..."
    echo "y" | sudo kubeadm reset -f -v5
    echo "Successfully reset Kubernetes."
fi

# Stop Kubernetes services using systemd
SERVICES=("kube-apiserver" "kube-controller-manager" "kube-scheduler" "etcd")
for SERVICE in "${SERVICES[@]}"; do
    if [ "$USE_SYSTEMCTL" = true ]; then
        if systemctl is-active --quiet $SERVICE; then
            echo "Stopping $SERVICE..."
            sudo systemctl stop $SERVICE || true
        else
            echo "$SERVICE is not active."
        fi
    else
        if pgrep "$SERVICE" >/dev/null; then
            echo "Killing $SERVICE process..."
            sudo pkill -9 "$SERVICE" || true
        else
            echo "$SERVICE process not found."
        fi
    fi
    # Clean up static manifest files, later created with kubeadm init
    if sudo test -f /etc/kubernetes/manifests/$SERVICE.yaml; then
        echo "Removing /etc/kubernetes/manifests/$SERVICE.yaml..."
        sudo rm -f /etc/kubernetes/manifests/$SERVICE.yaml || true
    fi
done

# Stop and remove Docker containers if Docker is used
if [ ! -z "$(sudo docker ps -a -q)" ]; then
    sudo docker stop $(sudo docker ps -a -q) || true
    sudo docker rm $(sudo docker ps -a -q) || true
fi

# Kill stubborn Kubernetes processes more carefully
PROCESSES=("kubelet" "kube-control" "kube-schedul" "kube-apiserver" "etcd")
for PROCESS in "${PROCESSES[@]}"; do
    while pgrep "$PROCESS" >/dev/null; do
        echo "Terminating $PROCESS..."
        sudo pkill -9 "$PROCESS" || true
        sleep 1
    done
done

# Check and free ports, check which process is using a port with: ss -tulpn | grep :PORTNUMBER
PORTS=(6443 10250 10257 10259 2379 2380)
for PORT in "${PORTS[@]}"; do
    if sudo ss -tulpn | grep ":$PORT" >/dev/null; then
        echo "Freeing port $PORT..."
        sudo fuser -k $PORT/tcp || true
    fi
done

# Clean up Kubernetes directories
sudo find /var/lib/kubelet -type d -exec umount {} \; 2>/dev/null || true
sudo ipvsadm --clear || true
sudo rm -rf /etc/cni/net.d || true
sudo rm -rf /etc/kubernetes/ || true
sudo rm -rf /var/lib/etcd || true
sudo rm -rf /var/lib/kubelet || true
sudo rm -rf /var/lib/dockershim || true
sudo rm -rf /var/run/kubernetes || true
sudo rm -rf /var/lib/cni/ || true
sudo rm -rf /root/.kube/ || true
sudo rm -rf "$HOME/.kube/" || true

# Remove all Kubernetes-related Docker or containerd images
if command -v docker &>/dev/null; then
    echo "Removing all Docker images..."
    if [ "$(sudo docker images -q)" ]; then
        sudo docker rmi $(sudo docker images -q) 2>/dev/null || true
    else
        echo "No Docker images to remove."
    fi
fi

# Remove containerd containers and images if crictl is installed
if command -v crictl &>/dev/null; then
    echo "Removing all containerd containers and images..."
    PODS=$(sudo crictl pods -q 2>/dev/null || true)
    CONTAINERS=$(sudo crictl ps -a -q 2>/dev/null || true)
    IMAGES=$(sudo crictl images -q 2>/dev/null || true)
    if [[ -n "$PODS" ]]; then
        sudo crictl stop $PODS >/dev/null 2>&1 || true
        sudo crictl rmp $PODS >/dev/null 2>&1 || true
    fi
    if [[ -n "$CONTAINERS" ]]; then
        sudo crictl rm $CONTAINERS >/dev/null 2>&1 || true
    fi
    if [[ -n "$IMAGES" ]]; then
        sudo crictl rmi $IMAGES >/dev/null 2>&1 || true
    fi
else
    echo "crictl not found; skipping containerd cleanup."
fi

if [ "$RESET_IPTABLES" = true ]; then
    # Reset iptables: Flush all default chains
    sudo iptables -F
    sudo iptables -t nat -F
    sudo iptables -t mangle -F
    # Reset iptables: Delete known custom chains safely
    for chain in FLANNEL-FWD FLANNEL-INGRESS FLANNEL-EGRESS; do
        sudo iptables -D FORWARD -j $chain 2>/dev/null || true
        sudo iptables -F $chain 2>/dev/null || true
        sudo iptables -X $chain 2>/dev/null || true
    done
    # Reset iptables: Delete all remaining user-defined chains
    sudo iptables -X || true
    sudo iptables -t nat -X || true
    sudo iptables -t mangle -X || true
fi
# Delete CNI interfaces
echo "Removing CNI network interfaces..."
sudo ip link delete cni0 2>/dev/null || true
sudo ip link delete flannel.1 2>/dev/null || true
sudo ip link delete weave 2>/dev/null || true

echo "Kubernetes is cleaned up."

# -----------------------------------------------------------------------------
# Kubernetes installation and configuration
# -----------------------------------------------------------------------------

echo
echo
echo "Installing Kubernetes..."
echo "Kubernetes version without suffix: $KUBEVERSIONWITHOUTSUFFIX"

# Install Kubernetes components
if [ -z "${CNIVERSION}" ]; then
    sudo env $APTVARS apt-get install -y kubernetes-cni
else
    sudo env $APTVARS apt-get install -y $APTOPTS kubernetes-cni=${CNIVERSION}
fi

# Ensure CNI plugins are installed (if missing bridge plugin)
if [ ! -f "/opt/cni/bin/bridge" ]; then
    echo "CNI bridge plugin not found in /opt/cni/bin. Installing CNI plugins..."
    CNI_PLUGINS_VERSION="v1.3.0"
    CNI_ARCH="amd64"
    case $(uname -m) in
    x86_64) CNI_ARCH="amd64" ;;
    aarch64) CNI_ARCH="arm64" ;;
    armv7l | armv6l) CNI_ARCH="arm" ;;
    *) echo "Unsupported architecture for CNI plugins: $(uname -m)" ;;
    esac

    if [ -n "$CNI_ARCH" ]; then
        sudo mkdir -p /opt/cni/bin
        curl -L "https://github.com/containernetworking/plugins/releases/download/${CNI_PLUGINS_VERSION}/cni-plugins-linux-${CNI_ARCH}-${CNI_PLUGINS_VERSION}.tgz" | sudo tar -C /opt/cni/bin -xz
        echo "Successfully installed CNI plugins"
    fi
fi

if [ -z "${KUBEVERSION}" ]; then
    sudo env $APTVARS apt-get install -y kubeadm kubelet kubectl
else
    sudo env $APTVARS apt-get install -y $APTOPTS kubeadm=${KUBEVERSION} kubelet=${KUBEVERSION} kubectl=${KUBEVERSION}
fi

# If kubeadm command is not available after install, reinstall
if ! sudo kubeadm version >/dev/null 2>&1; then
    echo "kubeadm is not available after install, retrying with --reinstall..."
    sudo env $APTVARS apt-get install -y --allow-change-held-packages --reinstall "kubeadm${KUBEVERSION:+=$KUBEVERSION}"
    if ! sudo kubeadm version >/dev/null 2>&1; then
        echo "ERROR: kubeadm still unavailable after reinstall."
        exit 1
    fi
fi

# If kubelet command is not available after install, reinstall
if ! sudo kubelet --version >/dev/null 2>&1; then
    echo "kubelet is not available after install, retrying with --reinstall..."
    sudo env $APTVARS apt-get install -y --allow-change-held-packages --reinstall "kubelet${KUBEVERSION:+=$KUBEVERSION}"
    if ! sudo kubelet --version >/dev/null 2>&1; then
        echo "ERROR: kubelet still unavailable after reinstall."
        exit 1
    fi
fi

# If kubectl command is not available after install, reinstall
if ! sudo kubectl version --client >/dev/null 2>&1; then
    echo "kubectl is not available after install, retrying with --reinstall..."
    sudo env $APTVARS apt-get install -y --allow-change-held-packages --reinstall "kubectl${KUBEVERSION:+=$KUBEVERSION}"
    if ! sudo kubectl version --client >/dev/null 2>&1; then
        echo "ERROR: kubectl still unavailable after reinstall."
        exit 1
    fi
fi

# Install containerd if not already installed
if ! command -v containerd >/dev/null 2>&1; then
    echo "containerd not found, installing..."
    sudo env $APTVARS apt-get install -y containerd.io
fi

sudo apt-mark hold docker.io kubernetes-cni kubelet kubeadm kubectl

# Unmask and enable kubelet service without starting it
if [ "$USE_SYSTEMCTL" = true ]; then
    sudo systemctl unmask kubelet || true
    sudo systemctl enable kubelet || true
    sudo systemctl daemon-reload || true
fi

# Ensure configurations are set for containerd
sudo mkdir -p /etc/containerd
if sudo test -f /etc/containerd/config.toml; then
    sudo cp -a /etc/containerd/config.toml /etc/containerd/config.toml.bak.$(date +%s)
    sudo chmod 644 /etc/containerd/config.toml
fi
sudo containerd config default | sudo tee /etc/containerd/config.toml >/dev/null
sudo chmod 644 /etc/containerd/config.toml
if [ "$CGROUP_DRIVER" = "systemd" ]; then
    sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
else
    sudo sed -i 's/SystemdCgroup = true/SystemdCgroup = false/' /etc/containerd/config.toml
fi
# Set the sandbox_image to match kubeadm defaults
sudo sed -i 's#^\(\s*\)sandbox_image = ".*"#\1sandbox_image = "registry.k8s.io/pause:3.10"#' /etc/containerd/config.toml
sudo sed -i '/^\s*systemd_cgroup\s*=\s*/d' /etc/containerd/config.toml
sudo sed -i '/^\s*PodSandboxImage\s*=\s*/d' /etc/containerd/config.toml
# If using the vfs storage driver use native snapshotter instead of overlayfs (see https://hexshift.medium.com/how-to-use-containerd-snapshotters-for-custom-storage-management-c252f574dfaa)
if [ "$DRIVER" = "vfs" ]; then
    echo "Docker storage-driver=vfs; configuring containerd to use native snapshotter"
    sudo sed -i 's/^\(\s*\)snapshotter = "overlayfs"/\1snapshotter = "native"/' /etc/containerd/config.toml
fi

# if ! sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml; then
#     echo "Using backup containerd configuration with SystemdCgroup = true."
#     cat <<EOF | sudo tee /etc/containerd/config.toml >/dev/null
# [plugins."io.containerd.grpc.v1.cri".containerd]
#   default_runtime_name = "runc"
#   [plugins."io.containerd.grpc.v1.cri".containerd.default_runtime.options]
#     SystemdCgroup = true
#   [plugins."io.containerd.grpc.v1.cri".containerd.runtimes.runc]
#     runtime_type = "io.containerd.runc.v2"
#     [plugins."io.containerd.grpc.v1.cri".containerd.runtimes.runc.options]
#       PodSandboxImage = "registry.k8s.io/pause:3.10"
# EOF
# fi

# Restart containerd service or start it as background process
if [ "$USE_SYSTEMCTL" = true ]; then
    sudo systemctl daemon-reload >/dev/null 2>&1 || true
    sudo systemctl restart containerd
else
    sudo pkill -x containerd >/dev/null 2>&1 || true
    sudo mkdir -p /run/containerd
    sudo sh -c 'nohup containerd --config /etc/containerd/config.toml >>/tmp/containerd.log 2>&1 &'
fi

# Ensure containerd socket directories exist
sudo mkdir -p /run/containerd /var/run/containerd
if [ ! /var/run/containerd/containerd.sock -ef /run/containerd/containerd.sock ]; then
    sudo ln -sf /run/containerd/containerd.sock /var/run/containerd/containerd.sock
fi

if ! command -v crictl >/dev/null 2>&1; then
    echo "crictl not found, installing..."
    sudo env $APTVARS apt-get install -y cri-tools
fi

# Configure crictl to connect to containerd socket
cat <<EOF | sudo tee /etc/crictl.yaml >/dev/null
runtime-endpoint: unix:///run/containerd/containerd.sock
image-endpoint: unix:///run/containerd/containerd.sock
timeout: 10
debug: false
EOF
sudo chmod 644 /etc/crictl.yaml
sleep 2

# Wait up to 30 seconds for containerd CRI to be ready
for i in $(seq 1 30); do
    if sudo crictl info >/dev/null 2>&1; then
        break
    fi
    sleep 1
done
if ! sudo crictl info >/dev/null 2>&1; then
    echo "ERROR: containerd CRI not ready"
    sudo crictl info 2>&1 || true
    if [ "$USE_SYSTEMCTL" = true ]; then
        echo "Containerd service status:"
        sudo systemctl status containerd --no-pager || true
        echo "Recent containerd logs:"
        sudo journalctl -u containerd --no-pager -n 50 || true
    else
        echo "Containerd process logs:"
        sudo tail -n 200 /tmp/containerd.log 2>/dev/null || true
        echo "Log for containerd grpc.v1.cri:"
        grep -i 'grpc.v1.cri' /tmp/containerd.log 2>/dev/null | tail -n +1 || true
    fi
    exit 1
fi
# Enable br_netfilter module and set sysctl params
sudo modprobe br_netfilter || true
sudo sysctl -w net.bridge.bridge-nf-call-iptables=1 net.bridge.bridge-nf-call-ip6tables=1 net.ipv4.ip_forward=1 >/dev/null

# Restart kubelet
if [ "$USE_SYSTEMCTL" = true ]; then
    sudo systemctl restart kubelet || true
else
    echo "Starting kubelet manually..."
    (for i in $(seq 1 120); do
        HAS_KUBELET_CONF=$(sudo test -s "/var/lib/kubelet/config.yaml" && echo "true" || echo "false")
        HAS_BOOTSTRAP_KUBELET_CONF=$(sudo test -s "/etc/kubernetes/bootstrap-kubelet.conf" && echo "true" || echo "false")
        HAS_KUBELET_CONF=$(sudo test -s "/etc/kubernetes/kubelet.conf" && echo "true" || echo "false")
        if [ "$HAS_KUBELET_CONF" = "true" ] && { [ "$HAS_BOOTSTRAP_KUBELET_CONF" = "true" ] || [ "$HAS_KUBELET_CONF" = "true" ]; }; then
            KUBELET_FLAGS="$(sudo grep '^KUBELET_KUBEADM_ARGS=' /var/lib/kubelet/kubeadm-flags.env 2>/dev/null | cut -d= -f2- | sed -e 's/^\"//' -e 's/\"$//' -e "s/^'//" -e "s/'$//")"
            if [[ "$KUBELET_FLAGS" != *"--cgroup-driver="* ]]; then
                KUBELET_FLAGS="$KUBELET_FLAGS --cgroup-driver=$CGROUP_DRIVER"
            fi

            sudo pkill -f '[k]ubelet' >/dev/null 2>&1 || true
            sudo setsid sh -c 'nohup kubelet \
                --config=/var/lib/kubelet/config.yaml \
                --bootstrap-kubeconfig=/etc/kubernetes/bootstrap-kubelet.conf \
                --kubeconfig=/etc/kubernetes/kubelet.conf \
                '"$KUBELET_FLAGS"' >>/tmp/kubelet.log 2>&1 < /dev/null &' >/dev/null 2>&1
            echo "Started kubelet manually with flags: $KUBELET_FLAGS"
            exit 0
        fi
        if ((i % 6 == 0)); then
            echo "Waiting for kubeadm configs: (config.yaml: $HAS_KUBELET_CONF, bootstrap-kubelet.conf: $HAS_BOOTSTRAP_KUBELET_CONF, kubelet.conf: $HAS_KUBELET_CONF)"
        fi
        sleep 5
    done) &
fi

# Pull required images for Kubernetes
echo "Pulling kube-apiserver, kube-controller-manager, kube-scheduler, kube-proxy, pause, etcd, and coredns..."
sudo kubeadm config images pull --kubernetes-version=${KUBEVERSIONWITHOUTSUFFIX} --cri-socket=unix:///run/containerd/containerd.sock

echo "Kubernetes components reinstalled and ready for initialization."

mkdir -p "$HOME/.kube"
sudo chown --recursive "${SUDO_USER:-$USER}" "$HOME/.kube/"

KUBEPROXY_MODE="ipvs"
if ! sudo modprobe ip_vs ip_vs_rr ip_vs_wrr ip_vs_sh nf_conntrack 2>/dev/null; then
    echo "IPVS modules not available, using kube-proxy iptables mode."
    KUBEPROXY_MODE="iptables"
fi

if [[ ${KUBEVERSIONWITHOUTSUFFIX} == 1.13.* ]]; then
    cat <<EOF | tee "$HOME/.kube/kube-config.yaml" >/dev/null
apiVersion: kubeadm.k8s.io/v1alpha3
kubernetesVersion: v${KUBEVERSIONWITHOUTSUFFIX}
kind: ClusterConfiguration
apiServer:
  certSANs:
    - 'localhost'
    - '127.0.0.1'
    - ${HOSTNAME}
    - ${IP_ADDRESS}
apiServerExtraArgs:
  feature-gates: "SCTPSupport=true"
networking:
  dnsDomain: cluster.local
  podSubnet: 10.244.0.0/16
  serviceSubnet: 10.96.0.0/12
---
apiVersion: kubeproxy.config.k8s.io/v1alpha1
kind: KubeProxyConfiguration
mode: ${KUBEPROXY_MODE}
EOF

elif [[ ${KUBEVERSIONWITHOUTSUFFIX} == 1.14.* ]]; then
    cat <<EOF | tee "$HOME/.kube/kube-config.yaml" >/dev/null
apiVersion: kubeadm.k8s.io/v1beta1
kubernetesVersion: v${KUBEVERSIONWITHOUTSUFFIX}
kind: ClusterConfiguration
apiServer:
  certSANs:
    - 'localhost'
    - '127.0.0.1'
    - ${HOSTNAME}
    - ${IP_ADDRESS}
apiServerExtraArgs:
  feature-gates: "SCTPSupport=true"
networking:
  dnsDomain: cluster.local
  podSubnet: 10.244.0.0/16
  serviceSubnet: 10.96.0.0/12
---
apiVersion: kubeproxy.config.k8s.io/v1alpha1
kind: KubeProxyConfiguration
mode: ${KUBEPROXY_MODE}
EOF

elif [[ ${KUBEVERSIONWITHOUTSUFFIX} == 1.1[5-9].* ]]; then
    cat <<EOF | tee "$HOME/.kube/kube-config.yaml" >/dev/null
apiVersion: kubeadm.k8s.io/v1beta2
kubernetesVersion: v${KUBEVERSIONWITHOUTSUFFIX}
kind: ClusterConfiguration
apiServer:
  certSANs:
    - 'localhost'
    - '127.0.0.1'
    - ${HOSTNAME}
    - ${IP_ADDRESS}
  extraArgs:
    feature-gates: "SCTPSupport=true"
networking:
  dnsDomain: cluster.local
  podSubnet: 10.244.0.0/16
  serviceSubnet: 10.96.0.0/12
---
apiVersion: kubeproxy.config.k8s.io/v1alpha1
kind: KubeProxyConfiguration
mode: ${KUBEPROXY_MODE}
EOF

else
    # In Kubernetes v1.20, the SCTPSupport feature gate reached General Availability (GA) and no longer needs to be specified.
    RESOLV_CONF="/run/systemd/resolve/resolv.conf"
    if ! sudo test -f "$RESOLV_CONF"; then
        RESOLV_CONF="/etc/resolv.conf"
    fi

    cat <<EOF | tee "$HOME/.kube/kube-config.yaml" >/dev/null
apiVersion: kubeadm.k8s.io/v1beta4
kind: InitConfiguration
nodeRegistration:
  criSocket: unix:///run/containerd/containerd.sock
---
apiVersion: kubeadm.k8s.io/v1beta4
kind: ClusterConfiguration
kubernetesVersion: v${KUBEVERSIONWITHOUTSUFFIX}
apiServer:
  certSANs:
    - 'localhost'
    - '127.0.0.1'
    - ${HOSTNAME}
    - ${IP_ADDRESS}
networking:
  dnsDomain: cluster.local
  podSubnet: 10.244.0.0/16
  serviceSubnet: 10.96.0.0/12
---
apiVersion: kubeproxy.config.k8s.io/v1alpha1
kind: KubeProxyConfiguration
mode: ${KUBEPROXY_MODE}
---
apiVersion: kubelet.config.k8s.io/v1beta1
kind: KubeletConfiguration
resolvConf: "${RESOLV_CONF}"
EOF
fi

if sudo test -f /etc/cni/net.d/10-flannel.conflist; then
    echo "Removing outdated Flannel CNI configuration..."
    sudo rm -rf /etc/cni/net.d/10-flannel.conflist
fi

# Configure Kube-Proxy ClusterRoleBinding
cat <<EOF | tee "$HOME/.kube/kube-proxy-rbac.yaml" >/dev/null
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: kube-proxy
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: system:node-proxier
subjects:
- kind: ServiceAccount
  name: kube-proxy
  namespace: kube-system
EOF

ATTEMPT=0
MAX_ATTEMPTS=5
until ((ATTEMPT++ == MAX_ATTEMPTS)); do
    if sudo test -d /etc/kubernetes/manifests; then
        sudo find /etc/kubernetes/manifests -name "*.yaml" -type f -delete 2>/dev/null || true
    fi

    if [[ $ATTEMPT -eq $MAX_ATTEMPTS ]]; then
        echo "Kubernetes Initialization: Making final attempt with verbose logging enabled..."
        if sudo kubeadm init --config "$HOME/.kube/kube-config.yaml" --v=5; then
            break
        fi
    else
        echo "Kubernetes Initialization: Attempt $ATTEMPT..."
        if sudo kubeadm init --config "$HOME/.kube/kube-config.yaml"; then
            break
        fi
        echo "Kubernetes Initialization: Attempt $ATTEMPT failed. Trying again in 10 seconds..."
        sleep 10
    fi
done
if [[ $ATTEMPT -gt $MAX_ATTEMPTS ]]; then
    echo "Kubernetes Initialization: All attempts at \"kubeadm init\" failed. Exiting..."
    exit 1
else
    echo "Successfully initialized Kubernetes."
    # Set the KUBECONFIG variable to the config file's location
    mkdir -p "$HOME/.kube"
    sudo chown --recursive "${SUDO_USER:-$USER}" "$HOME/.kube"
    export KUBECONFIG="$HOME/.kube/config"
    sudo cp -f /etc/kubernetes/admin.conf "$KUBECONFIG"
    sudo chown --recursive "${SUDO_USER:-$USER}" "$KUBECONFIG"
    sudo chmod 600 "$KUBECONFIG"
    # Make the admin.conf readable by all users (only root can write)
    sudo chmod 644 /etc/kubernetes/admin.conf
    sudo sed -i '/^KUBECONFIG=/d' /etc/environment
    echo 'KUBECONFIG='"$KUBECONFIG" | sudo tee -a /etc/environment >/dev/null
    source /etc/environment
    # If running as a non-root user set up kubeconfig for root also
    if [[ $(id -u) -ne 0 ]]; then
        sudo mkdir -p /root/.kube
        sudo cp -f /etc/kubernetes/admin.conf /root/.kube/config
        sudo chmod 600 /root/.kube/config
    fi
    if [ ! -f "$HOME/.bashrc" ]; then
        touch "$HOME/.bashrc"
    fi
    sudo sed -i '/^export KUBECONFIG=/d' "$HOME/.bashrc"
    echo "export KUBECONFIG=\"$KUBECONFIG\"" >>"$HOME/.bashrc"
    source "$HOME/.bashrc"
fi

# Wait for kube-apiserver to be ready
until kubectl get --raw='/readyz' >/dev/null 2>&1; do
    echo "Waiting for API server to be available..."
    sudo crictl ps -a
    sleep 2
done

echo "Applying Flannel CNI (Kube version $KUBEVERSION)..."
KUBE_MAJOR=$(echo $KUBEVERSION | cut -d '.' -f1)
KUBE_MINOR=$(echo $KUBEVERSION | cut -d '.' -f2)
# Ensure CNI directories exist
sudo mkdir -p /etc/cni/net.d /opt/cni/bin
if [[ $KUBE_MAJOR -eq 1 && $KUBE_MINOR -ge 28 ]]; then
    if ! kubectl apply -f "https://raw.githubusercontent.com/flannel-io/flannel/v${FLANNELV}/Documentation/kube-flannel.yml"; then
        echo "Failed to apply Flannel configuration."
        exit 1
    fi
    kubectl -n kube-flannel rollout status ds/kube-flannel-ds --timeout=180s || true
else
    # Use a specific Flannel version that does not include deprecated PSP for other Kubernetes versions
    echo "Removing PSP from Flannel Configuration..."
    mkdir -p configs_flannel_18.01
    wget -O configs_flannel_18.01/kube-flannel.yml https://raw.githubusercontent.com/flannel-io/flannel/v0.18.1/Documentation/kube-flannel.yml
    # Use sed to remove the PodSecurityPolicy section safely
    sed -i '/apiVersion: policy\/v1beta1/,/---/d' configs_flannel_18.01/kube-flannel.yml
    # Remove RBAC permissions related to PodSecurityPolicy
    sed -i '/- apiGroups: \['\''extensions'\''\]/,+4d' configs_flannel_18.01/kube-flannel.yml
    if ! kubectl apply -f "configs_flannel_18.01/kube-flannel.yml"; then
        echo "Failed to apply Flannel configuration."
        exit 1
    fi
    kubectl -n kube-flannel rollout status ds/kube-flannel-ds --timeout=180s || true
fi

if ! kubectl apply -f "$HOME/.kube/kube-proxy-rbac.yaml"; then
    echo "Failed to apply Kube-Proxy ClusterRoleBinding, skipping."
fi

echo "Waiting for Flannel CNI configuration to be created..."
for i in $(seq 1 120); do
    if sudo test -f /etc/cni/net.d/10-flannel.conflist || sudo find /etc/cni/net.d -maxdepth 1 -name '*.conflist' -print -quit | grep -q .; then
        break
    fi
    sleep 1
done

# Restart containerd if CRI shows NetworkReady is false after CNI setup
if ! sudo crictl info 2>/dev/null | grep -q '"NetworkReady": true'; then
    echo "Containerd CRI network not ready. Restarting to apply CNI configuration..."
    if [ "$USE_SYSTEMCTL" = true ]; then
        sudo systemctl restart containerd
    else
        sudo pkill -x containerd || true
        sudo setsid sh -c 'nohup containerd --config /etc/containerd/config.toml >>/tmp/containerd.log 2>&1 < /dev/null &' >/dev/null 2>&1
    fi
    for i in $(seq 1 30); do
        if sudo crictl info >/dev/null 2>&1; then
            break
        fi
        sleep 1
    done
    # Wait for NetworkReady condition
    for i in $(seq 1 10); do
        if sudo crictl info -o json | jq -e '.status.conditions[] | select(.type=="NetworkReady" and .status==true)' >/dev/null; then
            break
        fi
        sleep 1
    done
fi
for i in $(seq 1 120); do
    if ip link show flannel.1 >/dev/null 2>&1; then
        break
    fi
    sleep 1
done

echo "Waiting for nodes to be Ready..."
if ! kubectl wait --for=condition=Ready node --all --timeout=300s; then
    echo "Pods not running. Showing flannel pod status:"
    kubectl -n kube-flannel get pods -owide || true
fi

echo "Checking kubelet DNS and cgroupDriver settings..."
if sudo test -f /var/lib/kubelet/config.yaml; then
    echo "resolvConf: $(sudo grep -E '^resolvConf:' /var/lib/kubelet/config.yaml || echo '(not set)')"
    echo "cgroupDriver: $(sudo grep -E '^cgroupDriver:' /var/lib/kubelet/config.yaml || echo '(not set)')"
fi

echo "Checking CoreDNS rollout..."
if ! kubectl -n kube-system wait --for=condition=Available deploy/coredns --timeout=120s; then
    echo "CoreDNS not ready, collecting diagnostics..."
    kubectl -n kube-system get pods -owide
    kubectl -n kube-system describe deploy/coredns | tail -n +1 | sed 's/^/DESCRIBE: /'
    kubectl -n kube-system get events --sort-by=.lastTimestamp | tail -n 50 | sed 's/^/EVENT: /'

    echo "Patching CoreDNS to use DNS ${DNS_SERVER}..."
    # Wait for ConfigMap creation before patching to avoid mount errors
    for i in $(seq 1 60); do
        if kubectl -n kube-system get cm coredns >/dev/null 2>&1; then
            break
        fi
        sleep 1
    done
    kubectl -n kube-system get cm coredns -o yaml | sed -E "s|^([[:space:]]*forward[[:space:]]+\.[[:space:]]+)[^[:space:]]+([[:space:]]*\\{?)|\\1${DNS_SERVER}\\2|g" | kubectl apply -f -
    kubectl -n kube-system rollout restart deploy/coredns
fi

echo "CoreDNS status:"
kubectl -n kube-system get pods -l k8s-app=kube-dns -owide || true
kubectl -n kube-system wait --for=condition=Ready pods -l k8s-app=kube-dns --timeout=180s || true
kubectl -n kube-system wait --for=condition=Available deploy/coredns --timeout=180s || true

if [[ $KUBE_MAJOR -eq 1 && $KUBE_MINOR -ge 28 ]]; then
    echo "Removing taints from control-plane..."
    kubectl taint nodes --all node-role.kubernetes.io/control-plane:NoSchedule- >/dev/null 2>&1 || true
else
    echo "Removing taints from master..."
    kubectl taint nodes --all node-role.kubernetes.io/master-:NoSchedule- >/dev/null 2>&1 || true
fi
kubectl -n kube-flannel rollout status ds/kube-flannel-ds --timeout=180s || true

echo "Waiting for essential system pods to be ready..."
if [[ $KUBE_MAJOR -eq 1 && $KUBE_MINOR -ge 28 ]]; then
    wait_for_pods_running 7 kube-system
    wait_for_pods_running 1 kube-flannel
    echo "Removing taints from control-plane..."
    kubectl taint nodes --all node.kubernetes.io/not-ready:NoSchedule- node-role.kubernetes.io/control-plane:NoSchedule- || echo "Taint node-role.kubernetes.io/control-plane:NoSchedule not found."
else
    wait_for_pods_running 8 kube-system
    echo "Removing taints from master..."
    kubectl taint nodes --all node.kubernetes.io/not-ready:NoSchedule- node-role.kubernetes.io/master- || echo "Taint node-role.kubernetes.io/master not found."
fi

echo "Successfully installed Kubernetes."

# -----------------------------------------------------------------------------
# Helm installation
# -----------------------------------------------------------------------------

echo
echo
echo "Installing Helm ${HELMVERSIONWITHOUTSUFFIX}..."

# Determine the processor architecture
ARCH_SUFFIX=""
case $(uname -m) in
"x86_64")
    ARCH_SUFFIX="amd64"
    ;;
"aarch64")
    ARCH_SUFFIX="arm64"
    ;;
"armv7l" | "armv6l")
    ARCH_SUFFIX="arm"
    ;;
"i386" | "i686")
    ARCH_SUFFIX="386"
    ;;
"ppc64le")
    ARCH_SUFFIX="ppc64le"
    ;;
"s390x")
    ARCH_SUFFIX="s390x"
    ;;
"riscv64")
    ARCH_SUFFIX="riscv64"
    ;;
*)
    echo "Unsupported architecture for Helm: $(uname -m)"
    exit 1
    ;;
esac

# Create a temporary directory for the Helm installation process
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TEMP_DIR}"' EXIT

HELM_URL="https://get.helm.sh/helm-v${HELMVERSIONWITHOUTSUFFIX}-linux-${ARCH_SUFFIX}.tar.gz"
HELM_ARCHIVE="${TEMP_DIR}/helm-v${HELMVERSIONWITHOUTSUFFIX}-linux-${ARCH_SUFFIX}.tar.gz"

# Download Helm tarball if not already present
if [ ! -e "${HELM_ARCHIVE}" ]; then
    curl -fSL --http1.1 "${HELM_URL}" -o "${HELM_ARCHIVE}"
fi

# Verify if download succeeded and is a valid gzip file
if file "${HELM_ARCHIVE}" | grep -q 'gzip compressed data'; then
    # Extract Helm and move it to /usr/local/bin
    tar -xzvf "${HELM_ARCHIVE}" -C "${TEMP_DIR}"
    sudo mv "${TEMP_DIR}/linux-${ARCH_SUFFIX}/helm" /usr/local/bin/helm
    sudo chmod +x /usr/local/bin/helm
else
    echo "Helm archive download failed or file corrupted."
    exit 1
fi

# Remove any old Helm configurations
rm -rf "$HOME/.helm"

until helm version; do
    echo "Waiting for Helm to be ready"
    sleep 15
done

echo "Successfully installed Helm."

# -----------------------------------------------------------------------------
# Kubernetes configuration for local storage and Helm repo
# -----------------------------------------------------------------------------

echo "Preparing a master node (lower ID) for using local FS for PV"

if [[ $KUBE_MAJOR -eq 1 && $KUBE_MINOR -ge 28 ]]; then
    # Use 'control-plane' for Kubernetes version 1.28 and above
    PV_NODE_NAME=$(kubectl get nodes --selector='node-role.kubernetes.io/control-plane' -o jsonpath='{.items[0].metadata.name}')
else
    # Use 'master' for older Kubernetes versions
    PV_NODE_NAME=$(kubectl get nodes | grep master | awk '{print $1}' | sort | head -1)
fi

# Check if the PV_NODE_NAME is set to avoid errors
if [ -z "$PV_NODE_NAME" ]; then
    echo "ERROR: Unable to determine the node name."
    exit 1
fi

if [ "$PV_NODE_NAME" == "$HOSTNAME" ]; then
    sudo mkdir -p /opt/data/dashboard-data
    sudo chmod -R 755 /opt/data/dashboard-data
fi

kubectl label --overwrite nodes "$PV_NODE_NAME" local-storage=enable

# If HELM_REPO_HOST is set, add it to /etc/hosts
HELM_REPO_HOST="helm.ricinfra.local"

# Remove existing entries for the hostname from /etc/hosts
sudo sed -i "/$HELM_REPO_HOST/d" /etc/hosts || true
# Add the new entry to /etc/hosts
echo "127.0.0.1 $HELM_REPO_HOST" | sudo tee -a /etc/hosts || true

# Reset the shell's command hash table to recognize changes in available executables
hash -r

echo "Successfully completed the script."

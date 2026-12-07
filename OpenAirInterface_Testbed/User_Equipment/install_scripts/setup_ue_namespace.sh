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

SCRIPT_DIR=$(dirname "$(realpath "$0")")
cd "$SCRIPT_DIR"

UE_NUMBER="$1"

if [[ -z "$UE_NUMBER" ]]; then
    echo "ERROR: No UE number provided."
    echo "Usage: $0 <UE_NUMBER>"
    exit 1
fi
if ! [[ "$UE_NUMBER" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERROR: UE number must be a positive integer."
    exit 1
fi

UE_NAMESPACE="ue$UE_NUMBER"

# Give the UE its own network namespace and configure it to access the host network
NETWORK_INTERFACE=$(ip -4 route show default | awk 'NR == 1 {print $5}')

UE_HOST_IP=$(./get_ue_namespace_ip.sh host "$UE_NUMBER")
UE_NS_IP=$(./get_ue_namespace_ip.sh ue "$UE_NUMBER")
UE_SUBNET_ID=$(./get_ue_namespace_ip.sh subnet "$UE_NUMBER")
UE_PREFIX_LENGTH=$(./get_ue_namespace_ip.sh prefix)

if sudo ip netns list | grep -qE "^${UE_NAMESPACE}( |$)" &&
    ip link show "v-eth$UE_NUMBER" >/dev/null 2>&1 &&
    sudo ip netns exec "$UE_NAMESPACE" ip link show "v-$UE_NAMESPACE" >/dev/null 2>&1; then
    echo "Reusing existing namespace $UE_NAMESPACE and v-eth$UE_NUMBER."
else
    # Clean up existing artifacts for this UE
    sudo ip netns delete "$UE_NAMESPACE" 2>/dev/null || true
    sudo ip link delete "v-eth$UE_NUMBER" 2>/dev/null || true

    # Create namespace and veth pair
    sudo ip netns add "$UE_NAMESPACE"
    sudo ip link add "v-eth$UE_NUMBER" type veth peer name "v-$UE_NAMESPACE"
    sudo ip link set "v-$UE_NAMESPACE" netns "$UE_NAMESPACE"
fi

# Configure host side interface
sudo ip addr replace "$UE_HOST_IP/$UE_PREFIX_LENGTH" dev "v-eth$UE_NUMBER"
sudo ip link set "v-eth$UE_NUMBER" up
sudo ip route replace "$UE_SUBNET_ID/$UE_PREFIX_LENGTH" dev "v-eth$UE_NUMBER" src "$UE_HOST_IP"

# Configure NAT to masquerade traffic and allow forwarding
if [[ -n "$NETWORK_INTERFACE" ]]; then
    if ! sudo iptables -t nat -C POSTROUTING -s "$UE_SUBNET_ID/$UE_PREFIX_LENGTH" -o "$NETWORK_INTERFACE" -j MASQUERADE 2>/dev/null; then
        sudo iptables -t nat -A POSTROUTING -s "$UE_SUBNET_ID/$UE_PREFIX_LENGTH" -o "$NETWORK_INTERFACE" -j MASQUERADE
    fi
    if ! sudo iptables -C FORWARD -i "$NETWORK_INTERFACE" -o "v-eth$UE_NUMBER" -j ACCEPT 2>/dev/null; then
        sudo iptables -A FORWARD -i "$NETWORK_INTERFACE" -o "v-eth$UE_NUMBER" -j ACCEPT
    fi
    if ! sudo iptables -C FORWARD -o "$NETWORK_INTERFACE" -i "v-eth$UE_NUMBER" -j ACCEPT 2>/dev/null; then
        sudo iptables -A FORWARD -o "$NETWORK_INTERFACE" -i "v-eth$UE_NUMBER" -j ACCEPT
    fi
else
    echo "No default network interface found; skipping NAT and external forwarding."
fi

# If firewalld is active trust this veth so it doesn't ICMP-reject UE-host traffic
if command -v firewall-cmd &>/dev/null && sudo firewall-cmd --state &>/dev/null; then
    sudo firewall-cmd --zone=trusted --add-interface="v-eth$UE_NUMBER" &>/dev/null || true
fi

# Configure namespace side interface
sudo ip netns exec "$UE_NAMESPACE" ip link set dev lo up
sudo ip netns exec "$UE_NAMESPACE" ip addr replace "$UE_NS_IP/$UE_PREFIX_LENGTH" dev "v-$UE_NAMESPACE"
sudo ip netns exec "$UE_NAMESPACE" ip link set "v-$UE_NAMESPACE" up

# Set default route in namespace to point to host gateway
sudo ip netns exec "$UE_NAMESPACE" ip route replace default via "$UE_HOST_IP" dev "v-$UE_NAMESPACE"

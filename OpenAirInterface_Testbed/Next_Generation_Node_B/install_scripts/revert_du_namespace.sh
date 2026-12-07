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

# Do not exit immediately if a command fails
set +e

SCRIPT_DIR=$(dirname "$(realpath "$0")")
cd "$SCRIPT_DIR"

DU_NUMBER="$1"

if [[ -z "$DU_NUMBER" ]]; then
    echo "ERROR: No DU number provided."
    echo "Usage: $0 <DU_NUMBER>"
    exit 1
fi
if ! [[ "$DU_NUMBER" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERROR: DU number must be a positive integer."
    exit 1
fi

DU_NAMESPACE="du$DU_NUMBER"

NETWORK_INTERFACE=$(ip -4 route show default | awk 'NR == 1 {print $5}')

# Recalculate the IPs used during setup to identify resources to clean up
DU_SUBNET_ID=$(./get_du_namespace_ip.sh subnet "$DU_NUMBER") || exit 1
DU_HOST_IP=$(./get_du_namespace_ip.sh host "$DU_NUMBER") || exit 1
DU_NS_IP=$(./get_du_namespace_ip.sh du "$DU_NUMBER") || exit 1
DU_PREFIX_LENGTH=$(./get_du_namespace_ip.sh prefix) || exit 1

echo "Removing IP routes and addresses inside the namespace..."
sudo ip netns exec "$DU_NAMESPACE" ip route del default via "$DU_HOST_IP" dev "v-$DU_NAMESPACE" 2>/dev/null || true
sudo ip netns exec "$DU_NAMESPACE" ip addr del "$DU_NS_IP/$DU_PREFIX_LENGTH" dev "v-$DU_NAMESPACE" 2>/dev/null || true
sudo ip netns exec "$DU_NAMESPACE" ip link set "v-$DU_NAMESPACE" down 2>/dev/null || true
sudo ip route del "$DU_SUBNET_ID/$DU_PREFIX_LENGTH" dev "v-eth-du$DU_NUMBER" 2>/dev/null || true

echo "Removing iptables rules..."
# Match rules by veth and subnet so cleanup works without a current default interface
VETH="v-eth-du$DU_NUMBER"
SUBNET="$DU_SUBNET_ID/$DU_PREFIX_LENGTH"
sudo iptables -S FORWARD 2>/dev/null | grep -E -- " -[io] $VETH .*-j ACCEPT$" | while read -ra RULE; do
    RULE[0]="-D"
    sudo iptables "${RULE[@]}" 2>/dev/null || true
done
sudo iptables -t nat -S POSTROUTING 2>/dev/null | grep -F -- "-s $SUBNET " | grep -E -- " -j MASQUERADE$" | while read -ra RULE; do
    RULE[0]="-D"
    sudo iptables -t nat "${RULE[@]}" 2>/dev/null || true
done
if command -v firewall-cmd &>/dev/null && sudo firewall-cmd --state &>/dev/null; then
    sudo firewall-cmd --zone=trusted --remove-interface="v-eth-du$DU_NUMBER" &>/dev/null || true
fi

echo "Deleting the network devices..."
sudo ip link set "v-eth-du$DU_NUMBER" down 2>/dev/null || true
sudo ip link del "v-eth-du$DU_NUMBER" 2>/dev/null || true

echo "Deleting the network namespace..."
sudo ip netns delete "$DU_NAMESPACE" 2>/dev/null || true

echo "Successfully reverted the DU $DU_NUMBER namespace."

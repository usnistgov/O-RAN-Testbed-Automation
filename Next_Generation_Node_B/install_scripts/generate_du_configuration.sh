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

DU_NUMBER="$1"
if [ -z "$DU_NUMBER" ]; then
    echo "ERROR: A DU number must be provided as an argument."
    echo "    For example, $0 1"
    exit 1
fi
if ! [[ "$DU_NUMBER" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERROR: DU number must be a positive integer."
    exit 1
fi
if [ ! -f "configs/gnb.yaml" ]; then
    echo "ERROR: Base configuration file configs/gnb.yaml does not exist."
    exit 1
fi

CELL_RX_PORT=$((2000 + (DU_NUMBER - 1) * 2))
CELL_TX_PORT=$((CELL_RX_PORT + 1))
if [ "$CELL_TX_PORT" -gt 65535 ]; then
    echo "ERROR: DU $DU_NUMBER has a ZeroMQ port above 65535."
    exit 1
fi

DU_IP_INDEX=$((DU_NUMBER + 99))
DU_ADDRESS=$(python3 install_scripts/fetch_nth_ip.py "127.0.0.0/16" "$DU_IP_INDEX")
BASE_SRATE=$(yq eval '.ru_sdr.device_args' configs/gnb.yaml | sed -n 's/.*base_srate=\([^,]*\).*/\1/p')
if [ -z "$BASE_SRATE" ]; then
    echo "ERROR: base_srate was not found in configs/gnb.yaml."
    exit 1
fi

DU_CONFIG="configs/split_du${DU_NUMBER}.yaml"
cp configs/gnb.yaml "$DU_CONFIG"

if [ "$(yq eval '.cells | length' "$DU_CONFIG")" -gt 0 ]; then
    if [ "$(yq eval ".cells[] | select(.pci == $((DU_NUMBER - 1))) | .pci" "$DU_CONFIG")" != "$((DU_NUMBER - 1))" ]; then
        echo "ERROR: Cell $DU_NUMBER was not found in configs/gnb.yaml."
        exit 1
    fi
    yq eval -i ".cell_cfg = (.cell_cfg * (.cells[] | select(.pci == $((DU_NUMBER - 1)))))" "$DU_CONFIG"
fi

yq eval -i 'del(.cu_cp, .cells, .ran_node_name, .e2.enable_cu_cp_e2, .e2.enable_cu_up_e2, .pcap.ngap_enable, .pcap.ngap_filename, .pcap.n3_enable, .pcap.n3_filename, .pcap.e1ap_enable, .pcap.e1ap_filename, .pcap.e2ap_cu_cp_filename, .pcap.e2ap_cu_up_filename)' "$DU_CONFIG"
yq eval -i ".f1ap.addrs = \"127.0.0.100\" | .f1ap.bind_addrs = \"$DU_ADDRESS\" | .f1u.socket = [{\"bind_addr\": \"$DU_ADDRESS\"}]" "$DU_CONFIG"
yq eval -i ".gnb_du_id = $DU_NUMBER | .cell_cfg.pci = $((DU_NUMBER - 1)) | .cell_cfg.sector_id = $((DU_NUMBER - 1))" "$DU_CONFIG"
yq eval -i ".ru_sdr.device_args = \"fail_unlocked=true,tx_port=tcp://127.0.0.1:$CELL_RX_PORT,rx_port=tcp://127.0.0.1:$CELL_TX_PORT,base_srate=$BASE_SRATE\"" "$DU_CONFIG"
yq eval -i '.e2.addrs = (.e2.addr // .e2.addrs) | .e2.bind_addrs = (.e2.bind_addr // .e2.bind_addrs) | del(.e2.addr, .e2.bind_addr) | .e2 |= with_entries(select(.value != null))' "$DU_CONFIG"
yq eval -i ".log = {\"filename\": \"$PARENT_DIR/logs/split_du${DU_NUMBER}.log\", \"all_level\": \"warning\"}" "$DU_CONFIG"
yq eval -i ".pcap.mac_filename = \"$PARENT_DIR/logs/split_du${DU_NUMBER}_mac.pcap\" | .pcap.f1ap_filename = \"$PARENT_DIR/logs/split_du${DU_NUMBER}_f1ap.pcap\" | .pcap.f1u_filename = \"$PARENT_DIR/logs/split_du${DU_NUMBER}_f1u.pcap\" | .pcap.rlc_filename = \"$PARENT_DIR/logs/split_du${DU_NUMBER}_rlc.pcap\" | .pcap.e2ap_du_filename = \"$PARENT_DIR/logs/split_du${DU_NUMBER}_e2ap_du.pcap\"" "$DU_CONFIG"
yq eval -i ".remote_control.bind_addr = \"$DU_ADDRESS\"" "$DU_CONFIG"

echo "    Configured DU $DU_NUMBER."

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

E2AP_VERSION="E2AP_V3"  # E2AP_V1, E2AP_V2, E2AP_V3
KPM_VERSION="KPM_V3_00" # KPM_V2_03, KPM_V3_00

APTVARS="NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive"
if ! command -v realpath &>/dev/null; then
    echo "Package \"coreutils\" not found, installing..."
    sudo env $APTVARS apt-get install -y coreutils
fi

# Script directory from the called path, including symlinks
SCRIPT_DIR="$(cd "$(dirname "$0")" >/dev/null 2>&1 && pwd)"
PARENT_DIR="$(dirname "$SCRIPT_DIR")"
cd "$PARENT_DIR"

# Modify CMakeLists.txt to set E2AP_VERSION and KPM_VERSION (must match FlexRIC)
cd openairinterface5g
if [ -f "CMakeLists.txt" ]; then
    echo "Modifying CMakeLists.txt to set E2AP_VERSION to $E2AP_VERSION..."
    sed -i "s/set(E2AP_VERSION \"[^\"]*\"/set(E2AP_VERSION \"$E2AP_VERSION\"/" CMakeLists.txt
fi
if [ -f "CMakeLists.txt" ]; then
    echo "Modifying CMakeLists.txt to set KPM_VERSION to $KPM_VERSION..."
    sed -i "s/set(KPM_VERSION \"[^\"]*\"/set(KPM_VERSION \"$KPM_VERSION\"/" CMakeLists.txt
fi
cd ..

# Apply patches to Duranta

# Add support for additional metrics in the KPM report
cd openairinterface5g
git restore openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.c
if [ ! -f "openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.previous.c" ]; then
    cp openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.c openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.previous.c
    cp openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.previous.c "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.previous.c"
fi
echo "Patching ran_func_kpm.c..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.c.patch"
cd ..

cd openairinterface5g
git restore openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.c
if [ ! -f "openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.previous.c" ]; then
    cp openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.c openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.previous.c
    cp openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.previous.c "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.previous.c"
fi
echo "Patching ran_func_kpm_subs.c..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.c.patch"
cd ..

# Support F1 UE Context Setup Failure notifications
cd openairinterface5g
git restore openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.h
if [ ! -f "openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.previous.h" ]; then
    cp openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.h openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.previous.h
    cp openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.previous.h "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.previous.h"
fi
echo "Patching nr_mac_gNB.h..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.h.patch"
cd ..

# Prevent exhaustion of UEs by releasing one CBRA UE when the UE list is full
cd openairinterface5g
git restore openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.c
if [ ! -f "openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.previous.c" ]; then
    cp openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.c openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.previous.c
    cp openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.previous.c "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.previous.c"
fi
echo "Patching mac_rrc_dl_handler.c..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.c.patch"
cd ..

# Avoid RNTI collisions with DU F1 mappings
cd openairinterface5g
git restore openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.c
if [ ! -f "openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.previous.c" ]; then
    cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.c openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.previous.c
    cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.previous.c "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.previous.c"
fi
echo "Patching gNB_scheduler_primitives.c for DU F1 RNTI collision checks..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.c.patch"
cd ..

# Preserve UE ownership when RA transitions to a full connected-UE list
cd openairinterface5g
git restore openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.c
if [ ! -f "openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.previous.c" ]; then
    cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.c openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.previous.c
fi
if [ ! -f "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.previous.c" ]; then
    cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.c "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.previous.c"
fi
echo "Patching gNB_scheduler_RA.c for RA transition failures..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.c.patch"
cd ..

cd openairinterface5g
git restore openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c
if [ ! -f "openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.previous.c" ]; then
    cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.previous.c
fi
if [ ! -f "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.previous.c" ]; then
    cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.previous.c"
fi
echo "Patching gNB_scheduler_ulsch.c for RA transition failures..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c.patch"
cd ..

# Do not leave a half-initialized CU handover context when an RRC transaction is active.
cd openairinterface5g
git restore openair2/RRC/NR/rrc_gNB_mobility.c
if [ ! -f "openair2/RRC/NR/rrc_gNB_mobility.previous.c" ]; then
    cp openair2/RRC/NR/rrc_gNB_mobility.c openair2/RRC/NR/rrc_gNB_mobility.previous.c
    cp openair2/RRC/NR/rrc_gNB_mobility.previous.c "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/RRC/NR/rrc_gNB_mobility.previous.c"
fi
echo "Patching rrc_gNB_mobility.c to guard F1 handovers during RRC transactions..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/RRC/NR/rrc_gNB_mobility.c.patch"
cd ..

cd openairinterface5g
git restore openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.c
if [ ! -f "openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.previous.c" ]; then
    cp openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.c openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.previous.c
    cp openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.previous.c "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.previous.c"
fi
echo "Patching ran_func_rc.c for handover support..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.c.patch"
cd ..

# This patch adds support for Linux Mint and Ubuntu 20.04
cd openairinterface5g
git restore cmake_targets/tools/build_helper
if [ ! -f "cmake_targets/tools/build_helper.previous" ]; then
    cp cmake_targets/tools/build_helper cmake_targets/tools/build_helper.previous
    cp cmake_targets/tools/build_helper.previous "$PARENT_DIR/install_patch_files/openairinterface5g/cmake_targets/tools/build_helper.previous"
fi
echo "Patching build_helper to extend Linux support..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/cmake_targets/tools/build_helper.patch"
cd ..

# This patch adds C++11 compatibility to the ZeroMQ ring buffer code
cd openairinterface5g
git restore radio/zmq/ring_buffer.cpp
if [ ! -f "radio/zmq/ring_buffer.previous.cpp" ]; then
    cp radio/zmq/ring_buffer.cpp radio/zmq/ring_buffer.previous.cpp
    cp radio/zmq/ring_buffer.previous.cpp "$PARENT_DIR/install_patch_files/openairinterface5g/radio/zmq/ring_buffer.previous.cpp"
fi
echo "Patching ring_buffer.cpp for C++11 compatibility..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/radio/zmq/ring_buffer.cpp.patch"
cd ..

cd openairinterface5g
git restore radio/zmq/zmq_imported.cpp
if [ ! -f "radio/zmq/zmq_imported.previous.cpp" ]; then
    cp radio/zmq/zmq_imported.cpp radio/zmq/zmq_imported.previous.cpp
    cp radio/zmq/zmq_imported.previous.cpp "$PARENT_DIR/install_patch_files/openairinterface5g/radio/zmq/zmq_imported.previous.cpp"
fi
echo "Patching zmq_imported.cpp for C++11 compatibility..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/radio/zmq/zmq_imported.cpp.patch"
cd ..

cd openairinterface5g
git restore radio/zmq/zmq_imported.h
if [ ! -f "radio/zmq/zmq_imported.previous.h" ]; then
    cp radio/zmq/zmq_imported.h radio/zmq/zmq_imported.previous.h
    cp radio/zmq/zmq_imported.previous.h "$PARENT_DIR/install_patch_files/openairinterface5g/radio/zmq/zmq_imported.previous.h"
fi
echo "Patching zmq_imported.h for C++11 compatibility..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/radio/zmq/zmq_imported.h.patch"
cd ..

# Patch nr_nas_msg.c for OpenSSL 1.1.x compatibility and NAS retry counter
cd openairinterface5g
git restore openair3/NAS/NR_UE/nr_nas_msg.c
if [ ! -f "openair3/NAS/NR_UE/nr_nas_msg.previous.c" ]; then
    cp openair3/NAS/NR_UE/nr_nas_msg.c openair3/NAS/NR_UE/nr_nas_msg.previous.c
    cp openair3/NAS/NR_UE/nr_nas_msg.previous.c "$PARENT_DIR/install_patch_files/openairinterface5g/openair3/NAS/NR_UE/nr_nas_msg.previous.c"
fi
echo "Patching nr_nas_msg.c for OpenSSL 1.1.x compatibility and NAS retry counter..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/openair3/NAS/NR_UE/nr_nas_msg.c.patch"
cd ..

# This patch fixes the bug where the gNB ID was swapped with the DU ID when sent over E2AP
cd openairinterface5g
git restore executables/nr-softmodem.c
if [ ! -f "executables/nr-softmodem.previous.c" ]; then
    cp executables/nr-softmodem.c executables/nr-softmodem.previous.c
    cp executables/nr-softmodem.previous.c "$PARENT_DIR/install_patch_files/openairinterface5g/executables/nr-softmodem.previous.c"
fi
echo "Patching nr-softmodem.c to fix bug with gNB ID handling for DUs and CUs..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/executables/nr-softmodem.c.patch"
cd ..

# Restore periodic RRC MeasurementReports using Duranta's SS-SINR measurement and report mapping
apply_oai_patch() {
    local SOURCE_FILE="$1"
    local PATCH_FILE="$PARENT_DIR/install_patch_files/openairinterface5g/${SOURCE_FILE}.patch"
    local EXTENSION="${SOURCE_FILE##*.}"
    local SOURCE_PREVIOUS="${SOURCE_FILE%.*}.previous.${EXTENSION}"
    local PREVIOUS_FILE="$PARENT_DIR/install_patch_files/openairinterface5g/${SOURCE_FILE%.*}.previous.${EXTENSION}"

    git restore -- "$SOURCE_FILE"
    if [ ! -f "$PATCH_FILE" ]; then
        echo "No optional patch for $SOURCE_FILE; leaving the Duranta source unchanged."
        return 0
    fi
    if [ ! -f "$SOURCE_PREVIOUS" ]; then
        cp "$SOURCE_FILE" "$SOURCE_PREVIOUS"
    fi
    if [ ! -f "$PREVIOUS_FILE" ]; then
        cp "$SOURCE_FILE" "$PREVIOUS_FILE"
    fi
    echo "Patching $SOURCE_FILE for periodic SS-SINR MeasurementReports..."
    git apply --verbose --ignore-whitespace "$PATCH_FILE"
}

SINR_RRC_PATCH_FILES=(
    openair1/PHY/NR_UE_ESTIMATION/nr_ue_measurements.c
    common/utils/nr/nr_common.c
    common/utils/nr/nr_common.h
    common/utils/nr/tests/test_nr_common.cpp
    openair2/COMMON/mac_messages_types.h
    openair2/LAYER2/NR_MAC_UE/nr_ue_procedures.c
    openair2/LAYER2/NR_MAC_UE/tests/test_nr_ue_ra_procedures.cpp
    openair2/RRC/NR/MESSAGES/asn1_msg.c
    openair2/RRC/NR/MESSAGES/asn1_msg.h
    openair2/RRC/NR/nr_rrc_defs.h
    openair2/RRC/NR/rrc_gNB.c
    openair2/NR_UE_PHY_INTERFACE/NR_IF_Module.h
    openair2/RRC/NR_UE/L2_interface_ue.c
    openair2/RRC/NR_UE/L2_interface_ue.h
    openair2/RRC/NR_UE/rrc_UE.c
    openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.h
)

cd openairinterface5g
for SOURCE_FILE in "${SINR_RRC_PATCH_FILES[@]}"; do
    apply_oai_patch "$SOURCE_FILE"
done
cd ..

# Return a UE Context Setup Failure to the CU instead of aborting the DU.
cd openairinterface5g
F1_SETUP_FAILURE_FILES=(
    openair2/COMMON/f1ap_messages_def.h
    openair2/COMMON/f1ap_messages_types.h
    openair2/F1AP/f1ap_cu_ue_context_management.c
    openair2/F1AP/f1ap_du_task.c
    openair2/F1AP/f1ap_du_ue_context_management.c
    openair2/F1AP/f1ap_du_ue_context_management.h
    openair2/F1AP/lib/f1ap_ue_context.c
    openair2/F1AP/lib/f1ap_ue_context.h
    openair2/F1AP/tests/f1ap_lib_test.c
    openair2/LAYER2/NR_MAC_gNB/mac_rrc_ul.h
    openair2/LAYER2/NR_MAC_gNB/mac_rrc_ul_direct.c
    openair2/LAYER2/NR_MAC_gNB/mac_rrc_ul_f1ap.c
)
git restore -- "${F1_SETUP_FAILURE_FILES[@]}"
for SOURCE_FILE in "${F1_SETUP_FAILURE_FILES[@]}"; do
    EXTENSION="${SOURCE_FILE##*.}"
    SOURCE_PREVIOUS="${SOURCE_FILE%.*}.previous.${EXTENSION}"
    PREVIOUS_FILE="$PARENT_DIR/install_patch_files/openairinterface5g/${SOURCE_FILE%.*}.previous.${EXTENSION}"
    if [ ! -f "$SOURCE_PREVIOUS" ]; then
        cp "$SOURCE_FILE" "$SOURCE_PREVIOUS"
    fi
    if [ ! -f "$PREVIOUS_FILE" ]; then
        cp "$SOURCE_FILE" "$PREVIOUS_FILE"
    fi
done
echo "Patching F1 UE Context Setup Failure handling..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/f1_ue_context_setup_failure.patch"
cd ..

# Skip late KPM/RLC reads after the DU F1 mapping has been removed.
cd openairinterface5g
F1_LOOKUP_FILES=(
    openair2/F1AP/f1ap_ids.c
    openair2/F1AP/f1ap_ids.h
    openair2/F1AP/f1ap_ids_test.c
    openair2/LAYER2/NR_MAC_gNB/main.c
    openair2/LAYER2/nr_rlc/nr_rlc_oai_api.c
)
git restore -- "${F1_LOOKUP_FILES[@]}"
for SOURCE_FILE in "${F1_LOOKUP_FILES[@]}"; do
    EXTENSION="${SOURCE_FILE##*.}"
    SOURCE_PREVIOUS="${SOURCE_FILE%.*}.previous.${EXTENSION}"
    PREVIOUS_FILE="$PARENT_DIR/install_patch_files/openairinterface5g/${SOURCE_FILE%.*}.previous.${EXTENSION}"
    if [ ! -f "$SOURCE_PREVIOUS" ]; then
        cp "$SOURCE_FILE" "$SOURCE_PREVIOUS"
    fi
    if [ ! -f "$PREVIOUS_FILE" ]; then
        cp "$SOURCE_FILE" "$PREVIOUS_FILE"
    fi
done
echo "Patching atomic DU F1 mapping lookups..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/f1_ue_mapping_lookup.patch"
cd ..

# Configure finite SRB PDCP reordering for repeated handovers
cd openairinterface5g
for SOURCE_FILE in \
    openair2/GNB_APP/gnb_config.c \
    openair2/GNB_APP/gnb_paramdef.h \
    openair2/LAYER2/nr_pdcp/nr_pdcp_configuration.h \
    openair2/RRC/NR/rrc_gNB_UE_context.c; do
    EXTENSION="${SOURCE_FILE##*.}"
    LOCAL_PREVIOUS_FILE="${SOURCE_FILE%.*}.previous.${EXTENSION}"
    PREVIOUS_FILE="$PARENT_DIR/install_patch_files/openairinterface5g/${SOURCE_FILE%.*}.previous.${EXTENSION}"
    git restore -- "$SOURCE_FILE"
    if [ ! -f "$LOCAL_PREVIOUS_FILE" ]; then
        cp "$SOURCE_FILE" "$LOCAL_PREVIOUS_FILE"
    fi
    if [ ! -f "$PREVIOUS_FILE" ]; then
        cp "$SOURCE_FILE" "$PREVIOUS_FILE"
    fi
done
echo "Patching SRB PDCP reordering configuration..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/pdcp_srb_configuration.patch"
cd ..

# Send initial NR-U delivery status after successful UE random access
cd openairinterface5g
for SOURCE_FILE in \
    openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.h \
    openair3/ocp-gtpu/gtp_itf.cpp \
    openair3/ocp-gtpu/gtp_itf.h; do
    EXTENSION="${SOURCE_FILE##*.}"
    SOURCE_PREVIOUS="${SOURCE_FILE%.*}.previous.${EXTENSION}"
    PREVIOUS_FILE="$PARENT_DIR/install_patch_files/openairinterface5g/${SOURCE_FILE%.*}.previous.${EXTENSION}"
    git restore -- "$SOURCE_FILE"
    if [ ! -f "$SOURCE_PREVIOUS" ]; then
        cp "$SOURCE_FILE" "$SOURCE_PREVIOUS"
    fi
    if [ ! -f "$PREVIOUS_FILE" ]; then
        cp "$SOURCE_FILE" "$PREVIOUS_FILE"
    fi
done
echo "Patching initial NR-U delivery status..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/f1_initial_nru_status.patch"
cd ..

# Make F1 Setup SMTC duration configurable while preserving the sf1 default
cd openairinterface5g
for SOURCE_FILE in openair2/LAYER2/NR_MAC_gNB/nr_radio_config.c openair2/LAYER2/NR_MAC_gNB/nr_radio_config.h; do
    EXTENSION="${SOURCE_FILE##*.}"
    SOURCE_PREVIOUS="${SOURCE_FILE%.*}.previous.${EXTENSION}"
    PREVIOUS_FILE="$PARENT_DIR/install_patch_files/openairinterface5g/${SOURCE_FILE%.*}.previous.${EXTENSION}"
    git restore -- "$SOURCE_FILE"
    if [ ! -f "$SOURCE_PREVIOUS" ]; then
        cp "$SOURCE_FILE" "$SOURCE_PREVIOUS"
    fi
    if [ ! -f "$PREVIOUS_FILE" ]; then
        cp "$SOURCE_FILE" "$PREVIOUS_FILE"
    fi
done
echo "Patching F1 Setup SMTC duration configuration..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/smtc_duration_configuration.patch"
cd ..

# Preserve distinct same-RNTI DCIs carried by different PDCCH candidates
cd openairinterface5g
SOURCE_FILE=openair1/PHY/NR_UE_TRANSPORT/dci_nr.c
SOURCE_PREVIOUS=openair1/PHY/NR_UE_TRANSPORT/dci_nr.previous.c
PREVIOUS_FILE="$PARENT_DIR/install_patch_files/openairinterface5g/openair1/PHY/NR_UE_TRANSPORT/dci_nr.previous.c"
git restore -- "$SOURCE_FILE"
if [ ! -f "$SOURCE_PREVIOUS" ]; then
    cp "$SOURCE_FILE" "$SOURCE_PREVIOUS"
fi
if [ ! -f "$PREVIOUS_FILE" ]; then
    cp "$SOURCE_FILE" "$PREVIOUS_FILE"
fi
echo "Patching PDCCH candidate deduplication..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/openairinterface5g/openair1/PHY/NR_UE_TRANSPORT/dci_nr.c.patch"
cd ..

echo
echo "Successfully patched Duranta OpenAirInterface."

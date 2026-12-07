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

# Script directory from the called path, including symlinks
SCRIPT_DIR="$(cd "$(dirname "$0")" >/dev/null 2>&1 && pwd)"
PARENT_DIR=$(dirname "$SCRIPT_DIR")
cd "$PARENT_DIR"

if [ ! -d openairinterface5g ]; then
    echo "Duranta directory not found. Please ensure you are in the correct parent directory, and that the oai/openairinterface5g repository has been cloned."
    exit 1
fi

if [ ! -d install_patch_files ]; then
    mkdir install_patch_files
fi

cd openairinterface5g
# Keep SRB patch separate from the per-file RRC patches while updating it
PDCP_SRB_PATCH="../install_patch_files/openairinterface5g/pdcp_srb_configuration.patch"
PDCP_SRB_FILES=(
    openair2/GNB_APP/gnb_config.c
    openair2/GNB_APP/gnb_paramdef.h
    openair2/LAYER2/nr_pdcp/nr_pdcp_configuration.h
    openair2/RRC/NR/nr_rrc_defs.h
    openair2/RRC/NR/rrc_gNB.c
    openair2/RRC/NR/rrc_gNB_UE_context.c
)
PDCP_SRB_TMP=$(mktemp -d)
for SOURCE_FILE in "${PDCP_SRB_FILES[@]}"; do
    mkdir -p "$PDCP_SRB_TMP/$(dirname "$SOURCE_FILE")"
    cp "$SOURCE_FILE" "$PDCP_SRB_TMP/$SOURCE_FILE"
done

# Keep interoperability fixes separate from existing per-file patches
INTEROPERABILITY_PATCHES=(
    ../install_patch_files/openairinterface5g/f1_initial_nru_status.patch
    ../install_patch_files/openairinterface5g/smtc_duration_configuration.patch
    ../install_patch_files/openairinterface5g/openair1/PHY/NR_UE_TRANSPORT/dci_nr.c.patch
)
INTEROPERABILITY_FILES=(
    "openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.c openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.h openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.h openair3/ocp-gtpu/gtp_itf.cpp openair3/ocp-gtpu/gtp_itf.h"
    "openair2/GNB_APP/gnb_config.c openair2/GNB_APP/gnb_paramdef.h openair2/LAYER2/NR_MAC_gNB/nr_radio_config.c openair2/LAYER2/NR_MAC_gNB/nr_radio_config.h"
    "openair1/PHY/NR_UE_TRANSPORT/dci_nr.c"
)
INTEROPERABILITY_TMP=$(mktemp -d)
trap 'rm -rf "$PDCP_SRB_TMP" "$INTEROPERABILITY_TMP"' EXIT
for PATCH_INDEX in "${!INTEROPERABILITY_PATCHES[@]}"; do
    for SOURCE_FILE in ${INTEROPERABILITY_FILES[$PATCH_INDEX]}; do
        if [ ! -f "$INTEROPERABILITY_TMP/final/$SOURCE_FILE" ]; then
            mkdir -p "$INTEROPERABILITY_TMP/final/$(dirname "$SOURCE_FILE")"
            cp "$SOURCE_FILE" "$INTEROPERABILITY_TMP/final/$SOURCE_FILE"
        fi
    done
done
for ((PATCH_INDEX = ${#INTEROPERABILITY_PATCHES[@]} - 1; PATCH_INDEX >= 0; PATCH_INDEX--)); do
    PATCH_FILE="${INTEROPERABILITY_PATCHES[$PATCH_INDEX]}"
    if git apply --reverse --check "$PATCH_FILE" 2>/dev/null; then
        git apply --reverse --verbose --ignore-whitespace "$PATCH_FILE"
    fi
done
# The SRB patch is applied before the interoperability patches, so it is reversed last
git apply --reverse --verbose --ignore-whitespace "$PDCP_SRB_PATCH"

# Update the patch files
git diff openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.c >../install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.c.patch
git diff openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.c >../install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.c.patch
git diff openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.h >../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.h.patch
git diff openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.c >../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.c.patch
git diff openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.c >../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.c.patch

# Update the previous versions of the files
git restore openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.c
cp openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.c ../install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.previous.c
cp openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.c openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.previous.c
git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm.c.patch

git diff openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.c >../install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.c.patch
git restore openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.c
cp openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.c ../install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.previous.c
cp openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.c openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.previous.c
git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.c.patch

git restore openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.c
cp openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.c ../install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.previous.c
cp openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.c openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.previous.c
git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_rc.c.patch

git restore openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.h
cp openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.h ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.previous.h
cp openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.h openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.previous.h
git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/nr_mac_gNB.h.patch

git restore openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.c
cp openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.c ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.previous.c
cp openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.c openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.previous.c
git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/mac_rrc_dl_handler.c.patch

git restore openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.c
cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.c ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.previous.c
cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.c openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.previous.c
git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_primitives.c.patch

# Preserve Duranta PHY/MAC SS-SINR through periodic UE RRC MeasurementReports
if git diff --quiet common/utils/nr/nr_common.c; then
    echo "No changes for common/utils/nr/nr_common.c"
else
    git diff common/utils/nr/nr_common.c >../install_patch_files/openairinterface5g/common/utils/nr/nr_common.c.patch
    git restore common/utils/nr/nr_common.c
    cp common/utils/nr/nr_common.c ../install_patch_files/openairinterface5g/common/utils/nr/nr_common.previous.c
    cp common/utils/nr/nr_common.c common/utils/nr/nr_common.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/common/utils/nr/nr_common.c.patch
fi

if git diff --quiet common/utils/nr/nr_common.h; then
    echo "No changes for common/utils/nr/nr_common.h"
else
    git diff common/utils/nr/nr_common.h >../install_patch_files/openairinterface5g/common/utils/nr/nr_common.h.patch
    git restore common/utils/nr/nr_common.h
    cp common/utils/nr/nr_common.h ../install_patch_files/openairinterface5g/common/utils/nr/nr_common.previous.h
    cp common/utils/nr/nr_common.h common/utils/nr/nr_common.previous.h
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/common/utils/nr/nr_common.h.patch
fi

if git diff --quiet common/utils/nr/tests/test_nr_common.cpp; then
    echo "No changes for common/utils/nr/tests/test_nr_common.cpp"
else
    git diff common/utils/nr/tests/test_nr_common.cpp >../install_patch_files/openairinterface5g/common/utils/nr/tests/test_nr_common.cpp.patch
    git restore common/utils/nr/tests/test_nr_common.cpp
    cp common/utils/nr/tests/test_nr_common.cpp ../install_patch_files/openairinterface5g/common/utils/nr/tests/test_nr_common.previous.cpp
    cp common/utils/nr/tests/test_nr_common.cpp common/utils/nr/tests/test_nr_common.previous.cpp
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/common/utils/nr/tests/test_nr_common.cpp.patch
fi

if git diff --quiet openair2/COMMON/mac_messages_types.h; then
    echo "No changes for openair2/COMMON/mac_messages_types.h"
else
    git diff openair2/COMMON/mac_messages_types.h >../install_patch_files/openairinterface5g/openair2/COMMON/mac_messages_types.h.patch
    git restore openair2/COMMON/mac_messages_types.h
    cp openair2/COMMON/mac_messages_types.h ../install_patch_files/openairinterface5g/openair2/COMMON/mac_messages_types.previous.h
    cp openair2/COMMON/mac_messages_types.h openair2/COMMON/mac_messages_types.previous.h
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/COMMON/mac_messages_types.h.patch
fi

if git diff --quiet openair2/LAYER2/NR_MAC_UE/nr_ue_procedures.c; then
    echo "No changes for openair2/LAYER2/NR_MAC_UE/nr_ue_procedures.c"
else
    git diff openair2/LAYER2/NR_MAC_UE/nr_ue_procedures.c >../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_UE/nr_ue_procedures.c.patch
    git restore openair2/LAYER2/NR_MAC_UE/nr_ue_procedures.c
    cp openair2/LAYER2/NR_MAC_UE/nr_ue_procedures.c ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_UE/nr_ue_procedures.previous.c
    cp openair2/LAYER2/NR_MAC_UE/nr_ue_procedures.c openair2/LAYER2/NR_MAC_UE/nr_ue_procedures.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_UE/nr_ue_procedures.c.patch
fi

if git diff --quiet openair2/LAYER2/NR_MAC_UE/tests/test_nr_ue_ra_procedures.cpp; then
    echo "No changes for openair2/LAYER2/NR_MAC_UE/tests/test_nr_ue_ra_procedures.cpp"
else
    git diff openair2/LAYER2/NR_MAC_UE/tests/test_nr_ue_ra_procedures.cpp >../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_UE/tests/test_nr_ue_ra_procedures.cpp.patch
    git restore openair2/LAYER2/NR_MAC_UE/tests/test_nr_ue_ra_procedures.cpp
    cp openair2/LAYER2/NR_MAC_UE/tests/test_nr_ue_ra_procedures.cpp ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_UE/tests/test_nr_ue_ra_procedures.previous.cpp
    cp openair2/LAYER2/NR_MAC_UE/tests/test_nr_ue_ra_procedures.cpp openair2/LAYER2/NR_MAC_UE/tests/test_nr_ue_ra_procedures.previous.cpp
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_UE/tests/test_nr_ue_ra_procedures.cpp.patch
fi

if git diff --quiet openair2/RRC/NR/MESSAGES/asn1_msg.c; then
    echo "No changes for openair2/RRC/NR/MESSAGES/asn1_msg.c"
else
    git diff openair2/RRC/NR/MESSAGES/asn1_msg.c >../install_patch_files/openairinterface5g/openair2/RRC/NR/MESSAGES/asn1_msg.c.patch
    git restore openair2/RRC/NR/MESSAGES/asn1_msg.c
    cp openair2/RRC/NR/MESSAGES/asn1_msg.c ../install_patch_files/openairinterface5g/openair2/RRC/NR/MESSAGES/asn1_msg.previous.c
    cp openair2/RRC/NR/MESSAGES/asn1_msg.c openair2/RRC/NR/MESSAGES/asn1_msg.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/RRC/NR/MESSAGES/asn1_msg.c.patch
fi

if git diff --quiet openair2/RRC/NR/MESSAGES/asn1_msg.h; then
    echo "No changes for openair2/RRC/NR/MESSAGES/asn1_msg.h"
else
    git diff openair2/RRC/NR/MESSAGES/asn1_msg.h >../install_patch_files/openairinterface5g/openair2/RRC/NR/MESSAGES/asn1_msg.h.patch
    git restore openair2/RRC/NR/MESSAGES/asn1_msg.h
    cp openair2/RRC/NR/MESSAGES/asn1_msg.h ../install_patch_files/openairinterface5g/openair2/RRC/NR/MESSAGES/asn1_msg.previous.h
    cp openair2/RRC/NR/MESSAGES/asn1_msg.h openair2/RRC/NR/MESSAGES/asn1_msg.previous.h
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/RRC/NR/MESSAGES/asn1_msg.h.patch
fi

if git diff --quiet openair2/RRC/NR/nr_rrc_defs.h; then
    echo "No changes for openair2/RRC/NR/nr_rrc_defs.h"
else
    git diff openair2/RRC/NR/nr_rrc_defs.h >../install_patch_files/openairinterface5g/openair2/RRC/NR/nr_rrc_defs.h.patch
    git restore openair2/RRC/NR/nr_rrc_defs.h
    cp openair2/RRC/NR/nr_rrc_defs.h ../install_patch_files/openairinterface5g/openair2/RRC/NR/nr_rrc_defs.previous.h
    cp openair2/RRC/NR/nr_rrc_defs.h openair2/RRC/NR/nr_rrc_defs.previous.h
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/RRC/NR/nr_rrc_defs.h.patch
fi

if git diff --quiet openair2/RRC/NR/rrc_gNB.c; then
    echo "No changes for openair2/RRC/NR/rrc_gNB.c"
else
    git diff openair2/RRC/NR/rrc_gNB.c >../install_patch_files/openairinterface5g/openair2/RRC/NR/rrc_gNB.c.patch
    git restore openair2/RRC/NR/rrc_gNB.c
    cp openair2/RRC/NR/rrc_gNB.c ../install_patch_files/openairinterface5g/openair2/RRC/NR/rrc_gNB.previous.c
    cp openair2/RRC/NR/rrc_gNB.c openair2/RRC/NR/rrc_gNB.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/RRC/NR/rrc_gNB.c.patch
fi

if git diff --quiet openair2/RRC/NR_UE/L2_interface_ue.c; then
    echo "No changes for openair2/RRC/NR_UE/L2_interface_ue.c"
else
    git diff openair2/RRC/NR_UE/L2_interface_ue.c >../install_patch_files/openairinterface5g/openair2/RRC/NR_UE/L2_interface_ue.c.patch
    git restore openair2/RRC/NR_UE/L2_interface_ue.c
    cp openair2/RRC/NR_UE/L2_interface_ue.c ../install_patch_files/openairinterface5g/openair2/RRC/NR_UE/L2_interface_ue.previous.c
    cp openair2/RRC/NR_UE/L2_interface_ue.c openair2/RRC/NR_UE/L2_interface_ue.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/RRC/NR_UE/L2_interface_ue.c.patch
fi

if git diff --quiet openair2/RRC/NR_UE/L2_interface_ue.h; then
    echo "No changes for openair2/RRC/NR_UE/L2_interface_ue.h"
else
    git diff openair2/RRC/NR_UE/L2_interface_ue.h >../install_patch_files/openairinterface5g/openair2/RRC/NR_UE/L2_interface_ue.h.patch
    git restore openair2/RRC/NR_UE/L2_interface_ue.h
    cp openair2/RRC/NR_UE/L2_interface_ue.h ../install_patch_files/openairinterface5g/openair2/RRC/NR_UE/L2_interface_ue.previous.h
    cp openair2/RRC/NR_UE/L2_interface_ue.h openair2/RRC/NR_UE/L2_interface_ue.previous.h
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/RRC/NR_UE/L2_interface_ue.h.patch
fi

if git diff --quiet openair2/RRC/NR_UE/rrc_UE.c; then
    echo "No changes for openair2/RRC/NR_UE/rrc_UE.c"
else
    git diff openair2/RRC/NR_UE/rrc_UE.c >../install_patch_files/openairinterface5g/openair2/RRC/NR_UE/rrc_UE.c.patch
    git restore openair2/RRC/NR_UE/rrc_UE.c
    cp openair2/RRC/NR_UE/rrc_UE.c ../install_patch_files/openairinterface5g/openair2/RRC/NR_UE/rrc_UE.previous.c
    cp openair2/RRC/NR_UE/rrc_UE.c openair2/RRC/NR_UE/rrc_UE.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/RRC/NR_UE/rrc_UE.c.patch
fi

if git diff --quiet openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.h; then
    echo "No changes for openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.h"
else
    git diff openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.h >../install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.h.patch
    git restore openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.h
    cp openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.h ../install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.previous.h
    cp openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.h openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.previous.h
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/E2AP/RAN_FUNCTION/O-RAN/ran_func_kpm_subs.h.patch
fi

# Update patches applied outside the RRC measurement group
if git diff --quiet cmake_targets/tools/build_helper; then
    echo "No changes for cmake_targets/tools/build_helper"
else
    git diff cmake_targets/tools/build_helper >../install_patch_files/openairinterface5g/cmake_targets/tools/build_helper.patch
    git restore cmake_targets/tools/build_helper
    cp cmake_targets/tools/build_helper ../install_patch_files/openairinterface5g/cmake_targets/tools/build_helper.previous

    cp cmake_targets/tools/build_helper cmake_targets/tools/build_helper.previous
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/cmake_targets/tools/build_helper.patch
fi

if git diff --quiet radio/zmq/ring_buffer.cpp; then
    echo "No changes for radio/zmq/ring_buffer.cpp"
else
    git diff radio/zmq/ring_buffer.cpp >../install_patch_files/openairinterface5g/radio/zmq/ring_buffer.cpp.patch
    git restore radio/zmq/ring_buffer.cpp
    cp radio/zmq/ring_buffer.cpp ../install_patch_files/openairinterface5g/radio/zmq/ring_buffer.previous.cpp
    cp radio/zmq/ring_buffer.cpp radio/zmq/ring_buffer.previous.cpp
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/radio/zmq/ring_buffer.cpp.patch
fi

if git diff --quiet radio/zmq/zmq_imported.cpp; then
    echo "No changes for radio/zmq/zmq_imported.cpp"
else
    git diff radio/zmq/zmq_imported.cpp >../install_patch_files/openairinterface5g/radio/zmq/zmq_imported.cpp.patch
    git restore radio/zmq/zmq_imported.cpp
    cp radio/zmq/zmq_imported.cpp ../install_patch_files/openairinterface5g/radio/zmq/zmq_imported.previous.cpp
    cp radio/zmq/zmq_imported.cpp radio/zmq/zmq_imported.previous.cpp
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/radio/zmq/zmq_imported.cpp.patch
fi

if git diff --quiet radio/zmq/zmq_imported.h; then
    echo "No changes for radio/zmq/zmq_imported.h"
else
    git diff radio/zmq/zmq_imported.h >../install_patch_files/openairinterface5g/radio/zmq/zmq_imported.h.patch
    git restore radio/zmq/zmq_imported.h
    cp radio/zmq/zmq_imported.h ../install_patch_files/openairinterface5g/radio/zmq/zmq_imported.previous.h
    cp radio/zmq/zmq_imported.h radio/zmq/zmq_imported.previous.h
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/radio/zmq/zmq_imported.h.patch
fi

if git diff --quiet openair3/NAS/NR_UE/nr_nas_msg.c; then
    echo "No changes for openair3/NAS/NR_UE/nr_nas_msg.c"
else
    git diff openair3/NAS/NR_UE/nr_nas_msg.c >../install_patch_files/openairinterface5g/openair3/NAS/NR_UE/nr_nas_msg.c.patch
    git restore openair3/NAS/NR_UE/nr_nas_msg.c
    cp openair3/NAS/NR_UE/nr_nas_msg.c ../install_patch_files/openairinterface5g/openair3/NAS/NR_UE/nr_nas_msg.previous.c
    cp openair3/NAS/NR_UE/nr_nas_msg.c openair3/NAS/NR_UE/nr_nas_msg.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair3/NAS/NR_UE/nr_nas_msg.c.patch
fi

if git diff --quiet executables/nr-softmodem.c; then
    echo "No changes for executables/nr-softmodem.c"
else
    git diff executables/nr-softmodem.c >../install_patch_files/openairinterface5g/executables/nr-softmodem.c.patch
    git restore executables/nr-softmodem.c
    cp executables/nr-softmodem.c ../install_patch_files/openairinterface5g/executables/nr-softmodem.previous.c
    cp executables/nr-softmodem.c executables/nr-softmodem.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/executables/nr-softmodem.c.patch
fi

if git diff --quiet openair1/PHY/NR_UE_ESTIMATION/nr_ue_measurements.c; then
    echo "No changes for openair1/PHY/NR_UE_ESTIMATION/nr_ue_measurements.c"
else
    git diff openair1/PHY/NR_UE_ESTIMATION/nr_ue_measurements.c >../install_patch_files/openairinterface5g/openair1/PHY/NR_UE_ESTIMATION/nr_ue_measurements.c.patch
    git restore openair1/PHY/NR_UE_ESTIMATION/nr_ue_measurements.c
    cp openair1/PHY/NR_UE_ESTIMATION/nr_ue_measurements.c ../install_patch_files/openairinterface5g/openair1/PHY/NR_UE_ESTIMATION/nr_ue_measurements.previous.c
    cp openair1/PHY/NR_UE_ESTIMATION/nr_ue_measurements.c openair1/PHY/NR_UE_ESTIMATION/nr_ue_measurements.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair1/PHY/NR_UE_ESTIMATION/nr_ue_measurements.c.patch
fi

if git diff --quiet openair2/NR_UE_PHY_INTERFACE/NR_IF_Module.h; then
    echo "No changes for openair2/NR_UE_PHY_INTERFACE/NR_IF_Module.h"
else
    git diff openair2/NR_UE_PHY_INTERFACE/NR_IF_Module.h >../install_patch_files/openairinterface5g/openair2/NR_UE_PHY_INTERFACE/NR_IF_Module.h.patch
    git restore openair2/NR_UE_PHY_INTERFACE/NR_IF_Module.h
    cp openair2/NR_UE_PHY_INTERFACE/NR_IF_Module.h ../install_patch_files/openairinterface5g/openair2/NR_UE_PHY_INTERFACE/NR_IF_Module.previous.h
    cp openair2/NR_UE_PHY_INTERFACE/NR_IF_Module.h openair2/NR_UE_PHY_INTERFACE/NR_IF_Module.previous.h
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/NR_UE_PHY_INTERFACE/NR_IF_Module.h.patch
fi

# Update MCC reliability patches
if git diff --quiet -- openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.c; then
    echo "No changes for openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.c; keeping the existing patch"
    cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.c ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.previous.c
    cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.c openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.previous.c
else
    git diff -- openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.c >../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.c.patch
    git restore -- openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.c
    cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.c ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.previous.c
    cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.c openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_RA.c.patch
fi

if git diff --quiet -- openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c; then
    echo "No changes for openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c; keeping the existing patch"
    cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.previous.c
    cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.previous.c
else
    git diff -- openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c >../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c.patch
    git restore -- openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c
    cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.previous.c
    cp openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/LAYER2/NR_MAC_gNB/gNB_scheduler_ulsch.c.patch
fi

if git diff --quiet -- openair2/RRC/NR/rrc_gNB_mobility.c; then
    echo "No changes for openair2/RRC/NR/rrc_gNB_mobility.c; keeping the existing patch"
    cp openair2/RRC/NR/rrc_gNB_mobility.c ../install_patch_files/openairinterface5g/openair2/RRC/NR/rrc_gNB_mobility.previous.c
    cp openair2/RRC/NR/rrc_gNB_mobility.c openair2/RRC/NR/rrc_gNB_mobility.previous.c
else
    git diff -- openair2/RRC/NR/rrc_gNB_mobility.c >../install_patch_files/openairinterface5g/openair2/RRC/NR/rrc_gNB_mobility.c.patch
    git restore -- openair2/RRC/NR/rrc_gNB_mobility.c
    cp openair2/RRC/NR/rrc_gNB_mobility.c ../install_patch_files/openairinterface5g/openair2/RRC/NR/rrc_gNB_mobility.previous.c
    cp openair2/RRC/NR/rrc_gNB_mobility.c openair2/RRC/NR/rrc_gNB_mobility.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/openair2/RRC/NR/rrc_gNB_mobility.c.patch
fi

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
F1_LOOKUP_FILES=(
    openair2/F1AP/f1ap_ids.c
    openair2/F1AP/f1ap_ids.h
    openair2/F1AP/f1ap_ids_test.c
    openair2/LAYER2/NR_MAC_gNB/main.c
    openair2/LAYER2/nr_rlc/nr_rlc_oai_api.c
)
F1_SETUP_FAILURE_PATCH=../install_patch_files/openairinterface5g/f1_ue_context_setup_failure.patch
if git diff --quiet -- "${F1_SETUP_FAILURE_FILES[@]}"; then
    echo "No changes for $F1_SETUP_FAILURE_PATCH; keeping the existing patch"
    for SOURCE_FILE in "${F1_SETUP_FAILURE_FILES[@]}"; do
        EXTENSION="${SOURCE_FILE##*.}"
        cp "$SOURCE_FILE" "../install_patch_files/openairinterface5g/${SOURCE_FILE%.*}.previous.${EXTENSION}"
        cp "$SOURCE_FILE" "${SOURCE_FILE%.*}.previous.${EXTENSION}"
    done
else
    git diff -- "${F1_SETUP_FAILURE_FILES[@]}" >"$F1_SETUP_FAILURE_PATCH"
    git restore -- "${F1_SETUP_FAILURE_FILES[@]}"
    for SOURCE_FILE in "${F1_SETUP_FAILURE_FILES[@]}"; do
        EXTENSION="${SOURCE_FILE##*.}"
        cp "$SOURCE_FILE" "../install_patch_files/openairinterface5g/${SOURCE_FILE%.*}.previous.${EXTENSION}"
        cp "$SOURCE_FILE" "${SOURCE_FILE%.*}.previous.${EXTENSION}"
    done
    git apply --verbose --ignore-whitespace "$F1_SETUP_FAILURE_PATCH"
fi

F1_LOOKUP_PATCH=../install_patch_files/openairinterface5g/f1_ue_mapping_lookup.patch
if git diff --quiet -- "${F1_LOOKUP_FILES[@]}"; then
    echo "No changes for $F1_LOOKUP_PATCH; keeping the existing patch"
    for SOURCE_FILE in "${F1_LOOKUP_FILES[@]}"; do
        EXTENSION="${SOURCE_FILE##*.}"
        cp "$SOURCE_FILE" "../install_patch_files/openairinterface5g/${SOURCE_FILE%.*}.previous.${EXTENSION}"
        cp "$SOURCE_FILE" "${SOURCE_FILE%.*}.previous.${EXTENSION}"
    done
else
    git diff -- "${F1_LOOKUP_FILES[@]}" >"$F1_LOOKUP_PATCH"
    git restore -- "${F1_LOOKUP_FILES[@]}"
    for SOURCE_FILE in "${F1_LOOKUP_FILES[@]}"; do
        EXTENSION="${SOURCE_FILE##*.}"
        cp "$SOURCE_FILE" "../install_patch_files/openairinterface5g/${SOURCE_FILE%.*}.previous.${EXTENSION}"
        cp "$SOURCE_FILE" "${SOURCE_FILE%.*}.previous.${EXTENSION}"
    done
    git apply --verbose --ignore-whitespace "$F1_LOOKUP_PATCH"
fi

git apply --verbose --ignore-whitespace ../install_patch_files/openairinterface5g/pdcp_srb_configuration.patch
for PATCH_INDEX in "${!INTEROPERABILITY_PATCHES[@]}"; do
    PATCH_FILE="${INTEROPERABILITY_PATCHES[$PATCH_INDEX]}"
    PATCH_BASE="$INTEROPERABILITY_TMP/$PATCH_INDEX.base"
    mkdir -p "$PATCH_BASE"
    for SOURCE_FILE in ${INTEROPERABILITY_FILES[$PATCH_INDEX]}; do
        mkdir -p "$PATCH_BASE/$(dirname "$SOURCE_FILE")"
        cp "$SOURCE_FILE" "$PATCH_BASE/$SOURCE_FILE"
    done

    if [ "$PATCH_FILE" = "../install_patch_files/openairinterface5g/openair1/PHY/NR_UE_TRANSPORT/dci_nr.c.patch" ]; then
        cp openair1/PHY/NR_UE_TRANSPORT/dci_nr.c ../install_patch_files/openairinterface5g/openair1/PHY/NR_UE_TRANSPORT/dci_nr.previous.c
        cp openair1/PHY/NR_UE_TRANSPORT/dci_nr.c openair1/PHY/NR_UE_TRANSPORT/dci_nr.previous.c
    fi

    git apply --verbose --ignore-whitespace "$PATCH_FILE"
    # Keep the F1 patch below the SMTC patch on shared files.
    if [ "$PATCH_INDEX" -ge 1 ]; then
        for SOURCE_FILE in ${INTEROPERABILITY_FILES[$PATCH_INDEX]}; do
            cp "$INTEROPERABILITY_TMP/final/$SOURCE_FILE" "$SOURCE_FILE"
        done
    fi

    NEW_PATCH="$INTEROPERABILITY_TMP/$PATCH_INDEX.patch"
    : >"$NEW_PATCH"
    for SOURCE_FILE in ${INTEROPERABILITY_FILES[$PATCH_INDEX]}; do
        diff -U3 --label "a/$SOURCE_FILE" --label "b/$SOURCE_FILE" \
            "$PATCH_BASE/$SOURCE_FILE" "$SOURCE_FILE" >>"$NEW_PATCH" || {
            STATUS=$?
            if [ "$STATUS" -ne 1 ]; then
                exit "$STATUS"
            fi
        }
    done
    if [ ! -s "$NEW_PATCH" ]; then
        echo "ERROR: Regenerated patch is empty: $PATCH_FILE"
        exit 1
    fi
    mv "$NEW_PATCH" "$PATCH_FILE"
done

for PATCH_FILES in "${INTEROPERABILITY_FILES[@]}"; do
    for SOURCE_FILE in $PATCH_FILES; do
        if ! cmp -s "$SOURCE_FILE" "$INTEROPERABILITY_TMP/final/$SOURCE_FILE"; then
            echo "ERROR: Interoperability patches did not reconstruct $SOURCE_FILE"
            exit 1
        fi
    done
done

cd ..

echo "Successfully updated patch files in the install_patch_files directory."

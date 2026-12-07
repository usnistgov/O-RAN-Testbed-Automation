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

FLEXRIC_DIR="${1:-"$PARENT_DIR/flexric"}"
if [ "$FLEXRIC_DIR" != "$PARENT_DIR/flexric" ]; then
    echo "Using alternative FlexRIC path for patching: $FLEXRIC_DIR"
fi

cd "$FLEXRIC_DIR"
git restore src/lib/3gpp/ie/gnb_du.c
if [ ! -f "src/lib/3gpp/ie/gnb_du.previous.c" ]; then
    cp src/lib/3gpp/ie/gnb_du.c src/lib/3gpp/ie/gnb_du.previous.c
    cp src/lib/3gpp/ie/gnb_du.previous.c "$PARENT_DIR/install_patch_files/flexric/src/lib/3gpp/ie/gnb_du.previous.c"
fi
echo "Patching gnb_du.c..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/src/lib/3gpp/ie/gnb_du.c.patch"
cd "$PARENT_DIR"

# Apply patch to FlexRIC to add support for RSRP in the KPI report
cd "$FLEXRIC_DIR"
git restore examples/xApp/c/monitor/xapp_kpm_moni.c
if [ ! -f "examples/xApp/c/monitor/xapp_kpm_moni.previous.c" ]; then
    cp examples/xApp/c/monitor/xapp_kpm_moni.c examples/xApp/c/monitor/xapp_kpm_moni.previous.c
    cp examples/xApp/c/monitor/xapp_kpm_moni.previous.c "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/monitor/xapp_kpm_moni.previous.c"
fi
echo "Patching xapp_kpm_moni.c..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/monitor/xapp_kpm_moni.c.patch"
cd "$PARENT_DIR"

# Apply patch to FlexRIC to add slice (SST + SD) support in RC xApp
cd "$FLEXRIC_DIR"
git restore examples/xApp/c/kpm_rc/xapp_kpm_rc.c
if [ ! -f "examples/xApp/c/kpm_rc/xapp_kpm_rc.previous.c" ]; then
    cp examples/xApp/c/kpm_rc/xapp_kpm_rc.c examples/xApp/c/kpm_rc/xapp_kpm_rc.previous.c
    cp examples/xApp/c/kpm_rc/xapp_kpm_rc.previous.c "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/kpm_rc/xapp_kpm_rc.previous.c"
fi
echo "Patching xapp_kpm_rc.c..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/kpm_rc/xapp_kpm_rc.c.patch"

git restore examples/xApp/c/kpm_rc/CMakeLists.txt
if [ ! -f "examples/xApp/c/kpm_rc/CMakeLists.previous.txt" ]; then
    cp examples/xApp/c/kpm_rc/CMakeLists.txt examples/xApp/c/kpm_rc/CMakeLists.previous.txt
    cp examples/xApp/c/kpm_rc/CMakeLists.previous.txt "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/kpm_rc/CMakeLists.previous.txt"
fi
echo "Patching CMakeLists.txt..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/kpm_rc/CMakeLists.txt.patch"
cd "$PARENT_DIR"

echo "Adding metrics_factory.h..."
cp "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/metrics_factory.h" "$FLEXRIC_DIR"/examples/xApp/c/

echo "Adding metrics_factory.c..."
cp "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/metrics_factory.c" "$FLEXRIC_DIR"/examples/xApp/c/

echo "Adding metrics_factory_test.c..."
cp "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/metrics_factory_test.c" "$FLEXRIC_DIR"/examples/xApp/c/

echo "Adding xapp_kpm_moni_write_to_csv.c..."
cp "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/monitor/xapp_kpm_moni_write_to_csv.c" "$FLEXRIC_DIR"/examples/xApp/c/monitor/

echo "Adding xapp_kpm_moni_write_to_influxdb.c..."
cp "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/monitor/xapp_kpm_moni_write_to_influxdb.c" "$FLEXRIC_DIR"/examples/xApp/c/monitor/

cd "$FLEXRIC_DIR"
git restore examples/xApp/c/CMakeLists.txt
if [ ! -f "examples/xApp/c/CMakeLists.previous.txt" ]; then
    cp examples/xApp/c/CMakeLists.txt examples/xApp/c/CMakeLists.previous.txt
fi
if [ ! -f "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/CMakeLists.previous.txt" ]; then
    cp examples/xApp/c/CMakeLists.txt "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/CMakeLists.previous.txt"
fi
echo "Patching CMakeLists.txt to build the handover xApp..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/CMakeLists.txt.patch"
mkdir -p examples/xApp/c/handover
cp "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/handover/CMakeLists.txt" examples/xApp/c/handover/
cp "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/handover/xapp_handover_trigger.c" examples/xApp/c/handover/
cd "$PARENT_DIR"

# Apply patch to add new xApp KPI monitor that logs output to logs/KPI_Metrics.csv
cd "$FLEXRIC_DIR"
git restore examples/xApp/c/monitor/CMakeLists.txt
if [ ! -f "examples/xApp/c/monitor/CMakeLists.previous.txt" ]; then
    cp examples/xApp/c/monitor/CMakeLists.txt examples/xApp/c/monitor/CMakeLists.previous.txt
    cp examples/xApp/c/monitor/CMakeLists.previous.txt "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/monitor/CMakeLists.previous.txt"
fi
echo "Patching CMakeLists.txt to list the new xApps for building..."
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/monitor/CMakeLists.txt.patch"

cd "$PARENT_DIR"

# Apply patch to FlexRIC to add support for disabling the SQLite database with cmake .. -DXAPP_DB=NONE_XAPP
cd "$FLEXRIC_DIR"
echo "Adding option to disable SQLite database..."
git restore README.md
if [ ! -f "README.previous.md" ]; then
    cp README.md README.previous.md
    cp README.previous.md "$PARENT_DIR/install_patch_files/flexric/disable_database_option/README.previous.md"
fi
git restore src/xApp/db/CMakeLists.txt
if [ ! -f "src/xApp/db/CMakeLists.previous.txt" ]; then
    cp src/xApp/db/CMakeLists.txt src/xApp/db/CMakeLists.previous.txt
    cp src/xApp/db/CMakeLists.previous.txt "$PARENT_DIR/install_patch_files/flexric/disable_database_option/src/xApp/db/CMakeLists.previous.txt"
fi
git restore src/xApp/db/db.c
if [ ! -f "src/xApp/db/db.previous.c" ]; then
    cp src/xApp/db/db.c src/xApp/db/db.previous.c
    cp src/xApp/db/db.previous.c "$PARENT_DIR/install_patch_files/flexric/disable_database_option/src/xApp/db/db.previous.c"
fi
git restore src/xApp/db/db.h
if [ ! -f "src/xApp/db/db.previous.h" ]; then
    cp src/xApp/db/db.h src/xApp/db/db.previous.h
    cp src/xApp/db/db.previous.h "$PARENT_DIR/install_patch_files/flexric/disable_database_option/src/xApp/db/db.previous.h"
fi
git restore src/xApp/db/db_generic.h
if [ ! -f "src/xApp/db/db_generic.previous.h" ]; then
    cp src/xApp/db/db_generic.h src/xApp/db/db_generic.previous.h
    cp src/xApp/db/db_generic.previous.h "$PARENT_DIR/install_patch_files/flexric/disable_database_option/src/xApp/db/db_generic.previous.h"
fi
git restore src/xApp/e42_xapp.c
if [ ! -f "src/xApp/e42_xapp.previous.c" ]; then
    cp src/xApp/e42_xapp.c src/xApp/e42_xapp.previous.c
    cp src/xApp/e42_xapp.previous.c "$PARENT_DIR/install_patch_files/flexric/disable_database_option/src/xApp/e42_xapp.previous.c"
fi
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/disable_database_option/patch.patch"
cd "$PARENT_DIR"

# Apply patch to FlexRIC to fix the E2 node ID
cd "$FLEXRIC_DIR"
echo "Patching FlexRIC to fix E2 node IDs..."
git restore examples/xApp/c/monitor/xapp_gtp_mac_rlc_pdcp_moni.c
git restore examples/xApp/c/monitor/xapp_rc_moni.c
git restore examples/xApp/c/orange/xapp_es_with_cell_util.c
git restore examples/xApp/c/slice/xapp_slice_moni_ctrl.c
git restore examples/xApp/c/tc/xapp_tc_all.c
git restore examples/xApp/c/keysight/xapp_keysight_kpm_rc.c
git restore test/agent-ric/test_near_ric.c
git restore test/agent-ric-xapp/test_ag_ric_xapp.c
git restore src/xApp/act_proc.c
git restore src/xApp/act_proc.h
git restore src/xApp/e42_xapp_api.h
git restore src/xApp/msg_dispatcher_xapp.c
git restore src/xApp/msg_dispatcher_xapp.h
git restore src/xApp/msg_handler_xapp.c
if [ ! -f "examples/xApp/c/monitor/xapp_gtp_mac_rlc_pdcp_moni.previous.c" ]; then
    cp examples/xApp/c/monitor/xapp_gtp_mac_rlc_pdcp_moni.c examples/xApp/c/monitor/xapp_gtp_mac_rlc_pdcp_moni.previous.c
    cp examples/xApp/c/monitor/xapp_gtp_mac_rlc_pdcp_moni.previous.c "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/monitor/xapp_gtp_mac_rlc_pdcp_moni.previous.c"
fi
if [ ! -f "examples/xApp/c/monitor/xapp_rc_moni.previous.c" ]; then
    cp examples/xApp/c/monitor/xapp_rc_moni.c examples/xApp/c/monitor/xapp_rc_moni.previous.c
    cp examples/xApp/c/monitor/xapp_rc_moni.previous.c "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/monitor/xapp_rc_moni.previous.c"
fi
if [ ! -f "examples/xApp/c/orange/xapp_es_with_cell_util.previous.c" ]; then
    cp examples/xApp/c/orange/xapp_es_with_cell_util.c examples/xApp/c/orange/xapp_es_with_cell_util.previous.c
    cp examples/xApp/c/orange/xapp_es_with_cell_util.previous.c "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/orange/xapp_es_with_cell_util.previous.c"
fi
if [ ! -f "examples/xApp/c/slice/xapp_slice_moni_ctrl.previous.c" ]; then
    cp examples/xApp/c/slice/xapp_slice_moni_ctrl.c examples/xApp/c/slice/xapp_slice_moni_ctrl.previous.c
    cp examples/xApp/c/slice/xapp_slice_moni_ctrl.previous.c "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/slice/xapp_slice_moni_ctrl.previous.c"
fi
if [ ! -f "examples/xApp/c/tc/xapp_tc_all.previous.c" ]; then
    cp examples/xApp/c/tc/xapp_tc_all.c examples/xApp/c/tc/xapp_tc_all.previous.c
    cp examples/xApp/c/tc/xapp_tc_all.previous.c "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/tc/xapp_tc_all.previous.c"
fi
if [ ! -f "examples/xApp/c/keysight/xapp_keysight_kpm_rc.previous.c" ]; then
    cp examples/xApp/c/keysight/xapp_keysight_kpm_rc.c examples/xApp/c/keysight/xapp_keysight_kpm_rc.previous.c
    cp examples/xApp/c/keysight/xapp_keysight_kpm_rc.previous.c "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/keysight/xapp_keysight_kpm_rc.previous.c"
fi
if [ ! -f "test/agent-ric/test_near_ric.previous.c" ]; then
    cp test/agent-ric/test_near_ric.c test/agent-ric/test_near_ric.previous.c
    cp test/agent-ric/test_near_ric.previous.c "$PARENT_DIR/install_patch_files/flexric/test/agent-ric/test_near_ric.previous.c"
fi
if [ ! -f "test/agent-ric-xapp/test_ag_ric_xapp.previous.c" ]; then
    cp test/agent-ric-xapp/test_ag_ric_xapp.c test/agent-ric-xapp/test_ag_ric_xapp.previous.c
    cp test/agent-ric-xapp/test_ag_ric_xapp.previous.c "$PARENT_DIR/install_patch_files/flexric/test/agent-ric-xapp/test_ag_ric_xapp.previous.c"
fi
if [ ! -f "src/xApp/act_proc.previous.c" ]; then
    cp src/xApp/act_proc.c src/xApp/act_proc.previous.c
    cp src/xApp/act_proc.previous.c "$PARENT_DIR/install_patch_files/flexric/src/xApp/act_proc.previous.c"
fi
if [ ! -f "src/xApp/act_proc.previous.h" ]; then
    cp src/xApp/act_proc.h src/xApp/act_proc.previous.h
    cp src/xApp/act_proc.previous.h "$PARENT_DIR/install_patch_files/flexric/src/xApp/act_proc.previous.h"
fi
if [ ! -f "src/xApp/e42_xapp_api.previous.h" ]; then
    cp src/xApp/e42_xapp_api.h src/xApp/e42_xapp_api.previous.h
    cp src/xApp/e42_xapp_api.previous.h "$PARENT_DIR/install_patch_files/flexric/src/xApp/e42_xapp_api.previous.h"
fi
if [ ! -f "src/xApp/msg_dispatcher_xapp.previous.c" ]; then
    cp src/xApp/msg_dispatcher_xapp.c src/xApp/msg_dispatcher_xapp.previous.c
    cp src/xApp/msg_dispatcher_xapp.previous.c "$PARENT_DIR/install_patch_files/flexric/src/xApp/msg_dispatcher_xapp.previous.c"
fi
if [ ! -f "src/xApp/msg_dispatcher_xapp.previous.h" ]; then
    cp src/xApp/msg_dispatcher_xapp.h src/xApp/msg_dispatcher_xapp.previous.h
    cp src/xApp/msg_dispatcher_xapp.previous.h "$PARENT_DIR/install_patch_files/flexric/src/xApp/msg_dispatcher_xapp.previous.h"
fi
if [ ! -f "src/xApp/msg_handler_xapp.previous.c" ]; then
    cp src/xApp/msg_handler_xapp.c src/xApp/msg_handler_xapp.previous.c
    cp src/xApp/msg_handler_xapp.previous.c "$PARENT_DIR/install_patch_files/flexric/src/xApp/msg_handler_xapp.previous.c"
fi
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/monitor/xapp_gtp_mac_rlc_pdcp_moni.c.patch"
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/monitor/xapp_rc_moni.c.patch"
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/orange/xapp_es_with_cell_util.c.patch"
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/slice/xapp_slice_moni_ctrl.c.patch"
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/tc/xapp_tc_all.c.patch"
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/examples/xApp/c/keysight/xapp_keysight_kpm_rc.c.patch"
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/test/agent-ric/test_near_ric.c.patch"
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/test/agent-ric-xapp/test_ag_ric_xapp.c.patch"
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/src/xApp/act_proc.c.patch"
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/src/xApp/act_proc.h.patch"
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/src/xApp/e42_xapp_api.h.patch"
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/src/xApp/msg_dispatcher_xapp.c.patch"
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/src/xApp/msg_dispatcher_xapp.h.patch"
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/src/xApp/msg_handler_xapp.c.patch"
cd "$PARENT_DIR"

# Reset synchronous wait state before transmission and return CONTROL ACK or FAILURE
cd "$FLEXRIC_DIR"
echo "Patching FlexRIC synchronous control responses..."
git restore src/xApp/e42_xapp.h
if [ ! -f "src/xApp/e42_xapp.previous.h" ]; then
    cp src/xApp/e42_xapp.h src/xApp/e42_xapp.previous.h
fi
if [ ! -f "$PARENT_DIR/install_patch_files/flexric/src/xApp/e42_xapp.previous.h" ]; then
    cp src/xApp/e42_xapp.h "$PARENT_DIR/install_patch_files/flexric/src/xApp/e42_xapp.previous.h"
fi
git restore src/xApp/sync_ui.h
if [ ! -f "src/xApp/sync_ui.previous.h" ]; then
    cp src/xApp/sync_ui.h src/xApp/sync_ui.previous.h
fi
if [ ! -f "$PARENT_DIR/install_patch_files/flexric/src/xApp/sync_ui.previous.h" ]; then
    cp src/xApp/sync_ui.h "$PARENT_DIR/install_patch_files/flexric/src/xApp/sync_ui.previous.h"
fi
git restore src/xApp/sync_ui.c
if [ ! -f "src/xApp/sync_ui.previous.c" ]; then
    cp src/xApp/sync_ui.c src/xApp/sync_ui.previous.c
fi
if [ ! -f "$PARENT_DIR/install_patch_files/flexric/src/xApp/sync_ui.previous.c" ]; then
    cp src/xApp/sync_ui.c "$PARENT_DIR/install_patch_files/flexric/src/xApp/sync_ui.previous.c"
fi
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/control_response_status.patch"
cd "$PARENT_DIR"

# # Apply patch to FlexRIC to make collectStartTime 64 bits for v02.01 and v02.03 (already fixed in v03.00) as per E2SM-KPM clause 8.3.12 and IETF RFC 5905 clause 6
# cd "$FLEXRIC_DIR"
# echo "Adding patch to make collectStartTime 64 bits in v02.01 and v02.03 as per E2SM-KPM clause 8.3.12 and IETF RFC 5905 clause 6..."
# git restore src/sm/kpm_sm/kpm_sm_v02.01/ie/kpm_data_ie/kpm_ric_info/kpm_ric_ind_hdr_frm_1.h
# git restore src/sm/kpm_sm/kpm_sm_v02.01/enc/enc_asn/enc_ric_ind_hdr_frm_1.c
# git restore src/sm/kpm_sm/kpm_sm_v02.01/dec/dec_asn/dec_ric_ind_hdr_frm_1.c
# git restore src/sm/kpm_sm/kpm_sm_v02.01/ie/asn/TimeStamp.c
# git restore src/sm/kpm_sm/kpm_sm_v02.03/ie/kpm_data_ie/kpm_ric_info/kpm_ric_ind_hdr_frm_1.h
# git restore src/sm/kpm_sm/kpm_sm_v02.03/enc/enc_asn/enc_ric_ind_hdr_frm_1.c
# git restore src/sm/kpm_sm/kpm_sm_v02.03/dec/dec_asn/dec_ric_ind_hdr_frm_1.c
# git restore src/sm/kpm_sm/kpm_sm_v02.03/ie/asn/TimeStamp.c
# if [ ! -f "src/sm/kpm_sm/kpm_sm_v02.01/ie/kpm_data_ie/kpm_ric_info/kpm_ric_ind_hdr_frm_1.previous.h" ]; then
# 	cp src/sm/kpm_sm/kpm_sm_v02.01/ie/kpm_data_ie/kpm_ric_info/kpm_ric_ind_hdr_frm_1.h src/sm/kpm_sm/kpm_sm_v02.01/ie/kpm_data_ie/kpm_ric_info/kpm_ric_ind_hdr_frm_1.previous.h
# 	cp src/sm/kpm_sm/kpm_sm_v02.01/ie/kpm_data_ie/kpm_ric_info/kpm_ric_ind_hdr_frm_1.previous.h "$PARENT_DIR/install_patch_files/flexric/fixed_64_bit_collectStartTime/src/sm/kpm_sm/kpm_sm_v02.01/ie/kpm_data_ie/kpm_ric_info/kpm_ric_ind_hdr_frm_1.previous.h"
# fi
# if [ ! -f "src/sm/kpm_sm/kpm_sm_v02.01/enc/enc_asn/enc_ric_ind_hdr_frm_1.previous.c" ]; then
# 	cp src/sm/kpm_sm/kpm_sm_v02.01/enc/enc_asn/enc_ric_ind_hdr_frm_1.c src/sm/kpm_sm/kpm_sm_v02.01/enc/enc_asn/enc_ric_ind_hdr_frm_1.previous.c
# 	cp src/sm/kpm_sm/kpm_sm_v02.01/enc/enc_asn/enc_ric_ind_hdr_frm_1.previous.c "$PARENT_DIR/install_patch_files/flexric/fixed_64_bit_collectStartTime/src/sm/kpm_sm/kpm_sm_v02.01/enc/enc_asn/enc_ric_ind_hdr_frm_1.previous.c"
# fi
# if [ ! -f "src/sm/kpm_sm/kpm_sm_v02.01/dec/dec_asn/dec_ric_ind_hdr_frm_1.previous.c" ]; then
# 	cp src/sm/kpm_sm/kpm_sm_v02.01/dec/dec_asn/dec_ric_ind_hdr_frm_1.c src/sm/kpm_sm/kpm_sm_v02.01/dec/dec_asn/dec_ric_ind_hdr_frm_1.previous.c
# 	cp src/sm/kpm_sm/kpm_sm_v02.01/dec/dec_asn/dec_ric_ind_hdr_frm_1.previous.c "$PARENT_DIR/install_patch_files/flexric/fixed_64_bit_collectStartTime/src/sm/kpm_sm/kpm_sm_v02.01/dec/dec_asn/dec_ric_ind_hdr_frm_1.previous.c"
# fi
# if [ ! -f "src/sm/kpm_sm/kpm_sm_v02.01/ie/asn/TimeStamp.previous.c" ]; then
# 	cp src/sm/kpm_sm/kpm_sm_v02.01/ie/asn/TimeStamp.c src/sm/kpm_sm/kpm_sm_v02.01/ie/asn/TimeStamp.previous.c
# 	cp src/sm/kpm_sm/kpm_sm_v02.01/ie/asn/TimeStamp.previous.c "$PARENT_DIR/install_patch_files/flexric/fixed_64_bit_collectStartTime/src/sm/kpm_sm/kpm_sm_v02.01/ie/asn/TimeStamp.previous.c"
# fi
# if [ ! -f "src/sm/kpm_sm/kpm_sm_v02.03/ie/kpm_data_ie/kpm_ric_info/kpm_ric_ind_hdr_frm_1.previous.h" ]; then
# 	cp src/sm/kpm_sm/kpm_sm_v02.03/ie/kpm_data_ie/kpm_ric_info/kpm_ric_ind_hdr_frm_1.h src/sm/kpm_sm/kpm_sm_v02.03/ie/kpm_data_ie/kpm_ric_info/kpm_ric_ind_hdr_frm_1.previous.h
# 	cp src/sm/kpm_sm/kpm_sm_v02.03/ie/kpm_data_ie/kpm_ric_info/kpm_ric_ind_hdr_frm_1.previous.h "$PARENT_DIR/install_patch_files/flexric/fixed_64_bit_collectStartTime/src/sm/kpm_sm/kpm_sm_v02.03/ie/kpm_data_ie/kpm_ric_info/kpm_ric_ind_hdr_frm_1.previous.h"
# fi
# if [ ! -f "src/sm/kpm_sm/kpm_sm_v02.03/enc/enc_asn/enc_ric_ind_hdr_frm_1.previous.c" ]; then
# 	cp src/sm/kpm_sm/kpm_sm_v02.03/enc/enc_asn/enc_ric_ind_hdr_frm_1.c src/sm/kpm_sm/kpm_sm_v02.03/enc/enc_asn/enc_ric_ind_hdr_frm_1.previous.c
# 	cp src/sm/kpm_sm/kpm_sm_v02.03/enc/enc_asn/enc_ric_ind_hdr_frm_1.previous.c "$PARENT_DIR/install_patch_files/flexric/fixed_64_bit_collectStartTime/src/sm/kpm_sm/kpm_sm_v02.03/enc/enc_asn/enc_ric_ind_hdr_frm_1.previous.c"
# fi
# if [ ! -f "src/sm/kpm_sm/kpm_sm_v02.03/dec/dec_asn/dec_ric_ind_hdr_frm_1.previous.c" ]; then
# 	cp src/sm/kpm_sm/kpm_sm_v02.03/dec/dec_asn/dec_ric_ind_hdr_frm_1.c src/sm/kpm_sm/kpm_sm_v02.03/dec/dec_asn/dec_ric_ind_hdr_frm_1.previous.c
# 	cp src/sm/kpm_sm/kpm_sm_v02.03/dec/dec_asn/dec_ric_ind_hdr_frm_1.previous.c "$PARENT_DIR/install_patch_files/flexric/fixed_64_bit_collectStartTime/src/sm/kpm_sm/kpm_sm_v02.03/dec/dec_asn/dec_ric_ind_hdr_frm_1.previous.c"
# fi
# if [ ! -f "src/sm/kpm_sm/kpm_sm_v02.03/ie/asn/TimeStamp.previous.c" ]; then
# 	cp src/sm/kpm_sm/kpm_sm_v02.03/ie/asn/TimeStamp.c src/sm/kpm_sm/kpm_sm_v02.03/ie/asn/TimeStamp.previous.c
# 	cp src/sm/kpm_sm/kpm_sm_v02.03/ie/asn/TimeStamp.previous.c "$PARENT_DIR/install_patch_files/flexric/fixed_64_bit_collectStartTime/src/sm/kpm_sm/kpm_sm_v02.03/ie/asn/TimeStamp.previous.c"
# fi
# git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/fixed_64_bit_collectStartTime/patch.patch"
# cd "$PARENT_DIR"

cd "$FLEXRIC_DIR"
git restore src/agent/e2_agent_api.c
if [ ! -f "src/agent/e2_agent_api.previous.c" ]; then
    cp src/agent/e2_agent_api.c src/agent/e2_agent_api.previous.c
    cp src/agent/e2_agent_api.previous.c "$PARENT_DIR/install_patch_files/flexric/src/agent/e2_agent_api.previous.c"
fi
git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/src/agent/e2_agent_api.c.patch"
cd "$PARENT_DIR"

cd "$FLEXRIC_DIR"

# Append CARR.PUSCHMCSDist [PUSCH_RBs] after CARR.PUSCHMCSDist.BinX.BinY.BinZ [] if not already present
if ! grep -q "^CARR\.PUSCHMCSDist \[PUSCH_RBs\]" src/sm/kpm_sm/28_552_kpm_meas.txt; then
    sed -i '/^CARR\.PUSCHMCSDist\.BinX\.BinY\.BinZ \[\]$/a CARR.PUSCHMCSDist [PUSCH_RBs]' src/sm/kpm_sm/28_552_kpm_meas.txt
fi

# Append L1M.SS-RSRP [dBm] after L1M.SS-RSRP.Bin [] if not already present
if ! grep -q "^L1M\.SS-RSRP \[dBm\]" src/sm/kpm_sm/28_552_kpm_meas.txt; then
    sed -i '/^L1M\.SS-RSRP\.Bin \[\]$/a L1M.SS-RSRP [dBm]' src/sm/kpm_sm/28_552_kpm_meas.txt
fi

# Append MR.NRScSSSINR [dB] after MR.NRScSSSINR.BinX [] if not already present
if ! grep -q "^MR\.NRScSSSINR \[dB\]" src/sm/kpm_sm/28_552_kpm_meas.txt; then
    sed -i '/^MR\.NRScSSSINR\.BinX \[\]$/a MR.NRScSSSINR [dB]' src/sm/kpm_sm/28_552_kpm_meas.txt
fi

# Increase FR_CONF_FILE_LEN from 128 to 1024 to prevent buffer overflows with long paths
echo "Patching FlexRIC conf_file.h to prevent long path buffer overflow..."
sed -i 's/#define FR_CONF_FILE_LEN 128/#define FR_CONF_FILE_LEN 1024/g' src/util/conf_file.h

cd "$PARENT_DIR"

# Ignore control requests for E2 nodes that disconnected while the xApp was active.
cd "$FLEXRIC_DIR"
for SOURCE_FILE in \
    src/ric/map_e2_node_sockaddr.h \
    src/ric/map_e2_node_sockaddr.c \
    src/ric/endpoint_ric.h \
    src/ric/endpoint_ric.c \
    src/ric/near_ric.c; do
    git restore -- "$SOURCE_FILE"
    EXTENSION="${SOURCE_FILE##*.}"
    LOCAL_PREVIOUS_FILE="${SOURCE_FILE%.*}.previous.$EXTENSION"
    PREVIOUS_FILE="$PARENT_DIR/install_patch_files/flexric/${SOURCE_FILE%.*}.previous.$EXTENSION"
    if [ ! -f "$LOCAL_PREVIOUS_FILE" ]; then
        cp "$SOURCE_FILE" "$LOCAL_PREVIOUS_FILE"
    fi
    if [ ! -f "$PREVIOUS_FILE" ]; then
        cp "$SOURCE_FILE" "$PREVIOUS_FILE"
    fi
    git apply --verbose --ignore-whitespace "$PARENT_DIR/install_patch_files/flexric/${SOURCE_FILE}.patch"
done
cd "$PARENT_DIR"

echo "Successfully patched FlexRIC."

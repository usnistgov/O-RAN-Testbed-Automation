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

if [ ! -d flexric ]; then
    echo "FlexRIC directory not found. Please ensure you are in the correct parent directory, and that the mosaic5g/flexric repository has been cloned."
    exit 1
fi

if [ ! -d install_patch_files ]; then
    mkdir install_patch_files
fi

cd flexric/

CONTROL_RESPONSE_PATCH="../install_patch_files/flexric/control_response_status.patch"
CONTROL_RESPONSE_FILES=(
    "src/xApp/e42_xapp.h"
    "src/xApp/e42_xapp.c"
    "src/xApp/sync_ui.h"
    "src/xApp/sync_ui.c"
    "src/xApp/msg_handler_xapp.c"
)
CONTROL_RESPONSE_TMP=$(mktemp -d)
trap 'rm -rf "$CONTROL_RESPONSE_TMP"' EXIT
for FILE in "${CONTROL_RESPONSE_FILES[@]}"; do
    mkdir -p "$CONTROL_RESPONSE_TMP/final/$(dirname "$FILE")"
    cp "$FILE" "$CONTROL_RESPONSE_TMP/final/$FILE"
done
if ! git apply --reverse --check --ignore-whitespace "$CONTROL_RESPONSE_PATCH"; then
    echo "ERROR: Unable to reverse $CONTROL_RESPONSE_PATCH"
    echo "The working tree may not contain the expected control-response patch."
    exit 1
fi
git apply --reverse --verbose --ignore-whitespace "$CONTROL_RESPONSE_PATCH"

# Preserve the unpatched e42_xapp.h baseline used by control_response_status.patch
cp src/xApp/e42_xapp.h ../install_patch_files/flexric/src/xApp/e42_xapp.previous.h
cp src/xApp/e42_xapp.h src/xApp/e42_xapp.previous.h

# Update the patch files
if git diff --quiet src/lib/3gpp/ie/gnb_du.c; then
    echo "No changes for src/lib/3gpp/ie/gnb_du.c; keeping the existing patch"
else
    git diff src/lib/3gpp/ie/gnb_du.c >../install_patch_files/flexric/src/lib/3gpp/ie/gnb_du.c.patch
    git restore src/lib/3gpp/ie/gnb_du.c
    cp src/lib/3gpp/ie/gnb_du.c ../install_patch_files/flexric/src/lib/3gpp/ie/gnb_du.previous.c
    cp src/lib/3gpp/ie/gnb_du.c src/lib/3gpp/ie/gnb_du.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/flexric/src/lib/3gpp/ie/gnb_du.c.patch
fi

cp examples/xApp/c/metrics_factory.h ../install_patch_files/flexric/examples/xApp/c/metrics_factory.h
cp examples/xApp/c/metrics_factory.c ../install_patch_files/flexric/examples/xApp/c/metrics_factory.c
cp examples/xApp/c/metrics_factory_test.c ../install_patch_files/flexric/examples/xApp/c/metrics_factory_test.c

cp examples/xApp/c/monitor/xapp_kpm_moni_write_to_csv.c ../install_patch_files/flexric/examples/xApp/c/monitor/xapp_kpm_moni_write_to_csv.c
cp examples/xApp/c/monitor/xapp_kpm_moni_write_to_influxdb.c ../install_patch_files/flexric/examples/xApp/c/monitor/xapp_kpm_moni_write_to_influxdb.c

mkdir -p ../install_patch_files/flexric/examples/xApp/c/handover
cp examples/xApp/c/handover/CMakeLists.txt ../install_patch_files/flexric/examples/xApp/c/handover/CMakeLists.txt
cp examples/xApp/c/handover/xapp_handover_trigger.c ../install_patch_files/flexric/examples/xApp/c/handover/xapp_handover_trigger.c

git restore examples/xApp/c/CMakeLists.txt
cp examples/xApp/c/CMakeLists.txt ../install_patch_files/flexric/examples/xApp/c/CMakeLists.previous.txt
cp examples/xApp/c/CMakeLists.txt examples/xApp/c/CMakeLists.previous.txt
sed -i '/^add_subdirectory(orange)$/iadd_subdirectory(handover)' examples/xApp/c/CMakeLists.txt
git diff --unified=1 examples/xApp/c/CMakeLists.txt >../install_patch_files/flexric/examples/xApp/c/CMakeLists.txt.patch

# Update the previous versions of the files
if git diff --quiet examples/xApp/c/monitor/xapp_kpm_moni.c; then
    echo "No changes for examples/xApp/c/monitor/xapp_kpm_moni.c; keeping the existing patch"
else
    git diff examples/xApp/c/monitor/xapp_kpm_moni.c >../install_patch_files/flexric/examples/xApp/c/monitor/xapp_kpm_moni.c.patch
    git restore examples/xApp/c/monitor/xapp_kpm_moni.c
    cp examples/xApp/c/monitor/xapp_kpm_moni.c ../install_patch_files/flexric/examples/xApp/c/monitor/xapp_kpm_moni.previous.c
    cp examples/xApp/c/monitor/xapp_kpm_moni.c examples/xApp/c/monitor/xapp_kpm_moni.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/flexric/examples/xApp/c/monitor/xapp_kpm_moni.c.patch
fi

if git diff --quiet examples/xApp/c/monitor/CMakeLists.txt; then
    echo "No changes for examples/xApp/c/monitor/CMakeLists.txt; keeping the existing patch"
else
    git diff examples/xApp/c/monitor/CMakeLists.txt >../install_patch_files/flexric/examples/xApp/c/monitor/CMakeLists.txt.patch
    git restore examples/xApp/c/monitor/CMakeLists.txt
    cp examples/xApp/c/monitor/CMakeLists.txt ../install_patch_files/flexric/examples/xApp/c/monitor/CMakeLists.previous.txt
    cp examples/xApp/c/monitor/CMakeLists.txt examples/xApp/c/monitor/CMakeLists.previous.txt
    git apply --verbose --ignore-whitespace ../install_patch_files/flexric/examples/xApp/c/monitor/CMakeLists.txt.patch
fi

if git diff --quiet examples/xApp/c/kpm_rc/xapp_kpm_rc.c; then
    echo "No changes for examples/xApp/c/kpm_rc/xapp_kpm_rc.c; keeping the existing patch"
else
    git diff examples/xApp/c/kpm_rc/xapp_kpm_rc.c >../install_patch_files/flexric/examples/xApp/c/kpm_rc/xapp_kpm_rc.c.patch
    git restore examples/xApp/c/kpm_rc/xapp_kpm_rc.c
    cp examples/xApp/c/kpm_rc/xapp_kpm_rc.c ../install_patch_files/flexric/examples/xApp/c/kpm_rc/xapp_kpm_rc.previous.c
    cp examples/xApp/c/kpm_rc/xapp_kpm_rc.c examples/xApp/c/kpm_rc/xapp_kpm_rc.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/flexric/examples/xApp/c/kpm_rc/xapp_kpm_rc.c.patch
fi

if git diff --quiet examples/xApp/c/kpm_rc/CMakeLists.txt; then
    echo "No changes for examples/xApp/c/kpm_rc/CMakeLists.txt; keeping the existing patch"
else
    git diff examples/xApp/c/kpm_rc/CMakeLists.txt >../install_patch_files/flexric/examples/xApp/c/kpm_rc/CMakeLists.txt.patch
    git restore examples/xApp/c/kpm_rc/CMakeLists.txt
    cp examples/xApp/c/kpm_rc/CMakeLists.txt ../install_patch_files/flexric/examples/xApp/c/kpm_rc/CMakeLists.previous.txt
    cp examples/xApp/c/kpm_rc/CMakeLists.txt examples/xApp/c/kpm_rc/CMakeLists.previous.txt
    git apply --verbose --ignore-whitespace ../install_patch_files/flexric/examples/xApp/c/kpm_rc/CMakeLists.txt.patch
fi

DISABLE_DATABASE_FILES=(
    "README.md"
    "src/xApp/db/CMakeLists.txt"
    "src/xApp/db/db.c"
    "src/xApp/db/db.h"
    "src/xApp/db/db_generic.h"
    "src/xApp/e42_xapp.c"
)
if git diff --quiet -- "${DISABLE_DATABASE_FILES[@]}"; then
    echo "No changes for the database-option patch; keeping the existing patch"
else
    git diff -- "${DISABLE_DATABASE_FILES[@]}" >../install_patch_files/flexric/disable_database_option/patch.patch
    git restore -- "${DISABLE_DATABASE_FILES[@]}"
    cp README.md ../install_patch_files/flexric/disable_database_option/README.previous.md
    cp README.md README.previous.md
    cp src/xApp/db/CMakeLists.txt ../install_patch_files/flexric/disable_database_option/src/xApp/db/CMakeLists.previous.txt
    cp src/xApp/db/CMakeLists.txt src/xApp/db/CMakeLists.previous.txt
    cp src/xApp/db/db.c ../install_patch_files/flexric/disable_database_option/src/xApp/db/db.previous.c
    cp src/xApp/db/db.c src/xApp/db/db.previous.c
    cp src/xApp/db/db.h ../install_patch_files/flexric/disable_database_option/src/xApp/db/db.previous.h
    cp src/xApp/db/db.h src/xApp/db/db.previous.h
    cp src/xApp/db/db_generic.h ../install_patch_files/flexric/disable_database_option/src/xApp/db/db_generic.previous.h
    cp src/xApp/db/db_generic.h src/xApp/db/db_generic.previous.h
    cp src/xApp/e42_xapp.c ../install_patch_files/flexric/disable_database_option/src/xApp/e42_xapp.previous.c
    cp src/xApp/e42_xapp.c src/xApp/e42_xapp.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/flexric/disable_database_option/patch.patch
fi

ADDITIONAL_PATCH_FILES=(
    "examples/xApp/c/monitor/xapp_gtp_mac_rlc_pdcp_moni.c"
    "examples/xApp/c/monitor/xapp_rc_moni.c"
    "examples/xApp/c/orange/xapp_es_with_cell_util.c"
    "examples/xApp/c/slice/xapp_slice_moni_ctrl.c"
    "examples/xApp/c/tc/xapp_tc_all.c"
    "examples/xApp/c/keysight/xapp_keysight_kpm_rc.c"
    "test/agent-ric/test_near_ric.c"
    "test/agent-ric-xapp/test_ag_ric_xapp.c"
    "src/xApp/act_proc.c"
    "src/xApp/act_proc.h"
    "src/xApp/e42_xapp_api.h"
    "src/xApp/msg_dispatcher_xapp.c"
    "src/xApp/msg_dispatcher_xapp.h"
    "src/xApp/msg_handler_xapp.c"
    "src/ric/map_e2_node_sockaddr.h"
    "src/ric/map_e2_node_sockaddr.c"
    "src/ric/endpoint_ric.h"
    "src/ric/endpoint_ric.c"
    "src/ric/near_ric.c"
)
for FILE in "${ADDITIONAL_PATCH_FILES[@]}"; do
    PATCH_FILE="../install_patch_files/flexric/$FILE.patch"
    mkdir -p "$(dirname "$PATCH_FILE")"
    if git diff --quiet "$FILE"; then
        echo "No changes for $FILE"
        continue
    fi
    git diff "$FILE" >"$PATCH_FILE"
    git restore "$FILE"
    mkdir -p "$(dirname "../install_patch_files/flexric/$FILE")"
    EXTENSION="${FILE##*.}"
    FILE_NO_EXT="${FILE%.*}"
    cp "$FILE" "../install_patch_files/flexric/$FILE_NO_EXT.previous.$EXTENSION"
    cp "$FILE" "$FILE_NO_EXT.previous.$EXTENSION"
    git apply --verbose --ignore-whitespace "$PATCH_FILE"
done

NEW_CONTROL_RESPONSE_PATCH="$CONTROL_RESPONSE_TMP/control_response_status.patch"
rm -f "$NEW_CONTROL_RESPONSE_PATCH"
touch "$NEW_CONTROL_RESPONSE_PATCH"
for FILE in "${CONTROL_RESPONSE_FILES[@]}"; do
    FINAL_FILE="$CONTROL_RESPONSE_TMP/final/$FILE"
    if cmp -s "$FILE" "$FINAL_FILE"; then
        continue
    fi
    diff -U3 --label "a/$FILE" --label "b/$FILE" "$FILE" "$FINAL_FILE" >>"$NEW_CONTROL_RESPONSE_PATCH" || {
        STATUS=$?
        if [ "$STATUS" -ne 1 ]; then
            echo "ERROR: Failed to generate diff for $FILE"
            exit "$STATUS"
        fi
    }
done
if [ -s "$NEW_CONTROL_RESPONSE_PATCH" ]; then
    mv "$NEW_CONTROL_RESPONSE_PATCH" "$CONTROL_RESPONSE_PATCH"
    echo "Updated control_response_status.patch"
else
    echo "No changes for control_response_status.patch; keeping the existing patch"
fi
git apply --verbose --ignore-whitespace "$CONTROL_RESPONSE_PATCH"
for FILE in "${CONTROL_RESPONSE_FILES[@]}"; do
    if ! cmp -s "$FILE" "$CONTROL_RESPONSE_TMP/final/$FILE"; then
        echo "ERROR: $CONTROL_RESPONSE_PATCH did not reconstruct $FILE correctly"
        exit 1
    fi
done

if ! git diff --quiet -- src/agent/e2_agent_api.c; then
    git diff -- src/agent/e2_agent_api.c >../install_patch_files/flexric/src/agent/e2_agent_api.c.patch
    git restore -- src/agent/e2_agent_api.c
    cp src/agent/e2_agent_api.c src/agent/e2_agent_api.previous.c
    cp src/agent/e2_agent_api.c ../install_patch_files/flexric/src/agent/e2_agent_api.previous.c
    git apply --verbose --ignore-whitespace ../install_patch_files/flexric/src/agent/e2_agent_api.c.patch
fi

cd ..

echo "Successfully updated patch files in the install_patch_files directory."

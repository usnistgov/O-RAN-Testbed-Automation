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

USE_ZMQ_CHANNEL_EMULATOR=true
USE_DURANTA_UE=true # True by default
USE_FLEXRIC=true
USE_HANDOVER_XAPP=true

# Script directory from the called path, including symlinks
SCRIPT_DIR="$(cd "$(dirname "$0")" >/dev/null 2>&1 && pwd)"
PARENT_DIR="$(dirname "$SCRIPT_DIR")"
cd "$PARENT_DIR"

SHOW_TERMINALS=false
while [[ $# -gt 0 ]]; do
    case "$1" in
    show | --show)
        SHOW_TERMINALS=true
        shift
        ;;
    help | -h | --help)
        echo "Usage: $0 [show] [help|-h|--help]"
        echo "  show       Show logs in new terminals"
        echo "  help, -h   Show this help message"
        exit 0
        ;;
    *)
        echo "ERROR: Unknown argument: $1"
        exit 1
        ;;
    esac
done

if [ "$USE_HANDOVER_XAPP" = "true" ] && [ "$USE_FLEXRIC" != "true" ]; then
    echo "ERROR: The handover xApp requires FlexRIC."
    exit 1
fi

if [ "$USE_ZMQ_CHANNEL_EMULATOR" != "true" ]; then
    echo "ERROR: This handover scenario requires the ZeroMQ channel emulator."
    exit 1
fi

if [ -n "$(./Next_Generation_Node_B/install_scripts/get_zmq_channel_emulator_config.sh --pids)" ]; then
    echo "The ZeroMQ Channel Emulator is already running. When it is no longer in use, run $PARENT_DIR/Next_Generation_Node_B/install_scripts/stop_zmq_channel_emulator.sh before starting the handover scenario." >&2
    exit 1
fi

UE_DIRECTORY="$PARENT_DIR/User_Equipment"
UE_READY_MESSAGE="PDU Session Establishment successful"
if [ "$USE_DURANTA_UE" = "true" ]; then
    UE_DIRECTORY="$PARENT_DIR/User_Equipment/OpenAirInterface_UE"
    UE_READY_MESSAGE="Received PDU Session Establishment Accept"
else
    echo "ERROR: Automatic SA NR handover requires the Duranta UE."
    exit 1
fi

CONFIGURATION_PENDING="$PARENT_DIR/.handover_configurations_pending"
REGENERATE_CONFIGURATIONS=false
if [ -f "$CONFIGURATION_PENDING" ]; then
    REGENERATE_CONFIGURATIONS=true
fi
if grep -q '^USE_DURANTA_UE=false$' generate_configurations.sh || grep -q '^USE_ZMQ_CHANNEL_EMULATOR=false$' generate_configurations.sh || grep -q '^USE_ZMQ_CHANNEL_EMULATOR=false$' Next_Generation_Node_B/generate_configurations.sh || ! grep -q '^RADIO_TYPE="ZMQ"' OpenAirInterface_Testbed/User_Equipment/generate_configurations.sh; then
    REGENERATE_CONFIGURATIONS=true
fi
if [ "$USE_FLEXRIC" = "true" ] && { grep -q '^USE_FLEXRIC=false$' generate_configurations.sh || grep -q '^USE_FLEXRIC=false$' Next_Generation_Node_B/generate_configurations.sh; }; then
    REGENERATE_CONFIGURATIONS=true
fi

if [ "$REGENERATE_CONFIGURATIONS" = "true" ]; then
    touch "$CONFIGURATION_PENDING"
fi

cd Next_Generation_Node_B
sed -i 's/^USE_DURANTA_UE=false$/USE_DURANTA_UE=true/' ../generate_configurations.sh
sed -i 's/^USE_DURANTA_UE=false$/USE_DURANTA_UE=true/' ../run.sh
sed -i 's/^USE_DURANTA_UE=false$/USE_DURANTA_UE=true/' ../full_install.sh
sed -i 's/^USE_DURANTA_UE=false$/USE_DURANTA_UE=true/' install_scripts/validate_zmq_channel_emulator_config.sh

if [ "$USE_FLEXRIC" = "true" ]; then
    sed -i 's/^USE_FLEXRIC=false$/USE_FLEXRIC=true/' ../full_install.sh
    sed -i 's/^USE_FLEXRIC=false$/USE_FLEXRIC=true/' ../full_uninstall.sh
    sed -i 's/^USE_FLEXRIC=false$/USE_FLEXRIC=true/' ../generate_configurations.sh
    sed -i 's/^USE_FLEXRIC=false$/USE_FLEXRIC=true/' ../run.sh
    sed -i 's/^USE_FLEXRIC=false$/USE_FLEXRIC=true/' ../stop.sh
    sed -i 's/^USE_FLEXRIC=false$/USE_FLEXRIC=true/' generate_configurations.sh
fi

sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' ../run.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' ../generate_configurations.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' run.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' generate_configurations.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' is_running.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' run_background.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' stop.sh
cd "$PARENT_DIR"

cd OpenAirInterface_Testbed
sed -i 's/^RADIO_TYPE=.*$/RADIO_TYPE="ZMQ" # Set to "SIMU", "ZMQ", or "USRP"/' User_Equipment/full_install.sh
sed -i 's/^RADIO_TYPE=.*$/RADIO_TYPE="ZMQ" # Set to "SIMU", "ZMQ", or "USRP"/' User_Equipment/generate_configurations.sh
sed -i 's/^RADIO_TYPE=.*$/RADIO_TYPE="ZMQ" # Set to "SIMU", "ZMQ", or "USRP"/' Next_Generation_Node_B/full_install.sh
sed -i 's/^RADIO_TYPE=.*$/RADIO_TYPE="ZMQ"                   # Set to "SIMU", "ZMQ", or "USRP"/' Next_Generation_Node_B/generate_configurations.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' run.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' run_handover_scenario.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' run_with_grafana_dashboard.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' User_Equipment/run.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' User_Equipment/run_background.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' User_Equipment/run_gdb.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' Next_Generation_Node_B/run.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' Next_Generation_Node_B/run_background.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' Next_Generation_Node_B/run_gdb.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' Next_Generation_Node_B/run_split_du.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' Next_Generation_Node_B/is_running.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' Next_Generation_Node_B/stop.sh
cd "$PARENT_DIR"

if [ ! -f "OpenAirInterface_Testbed/Next_Generation_Node_B/openairinterface5g/cmake_targets/ran_build/build/nr-softmodem" ] || [ ! -f "OpenAirInterface_Testbed/Next_Generation_Node_B/openairinterface5g/cmake_targets/ran_build/build/liboai_zmqdevif.so" ]; then
    echo "Installing Duranta gNB with ZeroMQ support..."
    cd OpenAirInterface_Testbed/Next_Generation_Node_B
    ./full_install.sh
    cd "$PARENT_DIR"
fi
if [ ! -f "OpenAirInterface_Testbed/Next_Generation_Node_B/openairinterface5g/cmake_targets/ran_build/build/nr-softmodem" ] || [ ! -f "OpenAirInterface_Testbed/Next_Generation_Node_B/openairinterface5g/cmake_targets/ran_build/build/liboai_zmqdevif.so" ]; then
    echo "ERROR: Duranta gNB was not built with ZeroMQ support."
    exit 1
fi

if [ ! -f "$UE_DIRECTORY/openairinterface5g/cmake_targets/ran_build/build/nr-uesoftmodem" ] || [ ! -f "$UE_DIRECTORY/openairinterface5g/cmake_targets/ran_build/build/liboai_zmqdevif.so" ]; then
    echo "Installing Duranta UE with ZeroMQ support..."
    cd "$UE_DIRECTORY"
    ./full_install.sh
    cd "$PARENT_DIR"
fi
if [ ! -f "$UE_DIRECTORY/openairinterface5g/cmake_targets/ran_build/build/nr-uesoftmodem" ] || [ ! -f "$UE_DIRECTORY/openairinterface5g/cmake_targets/ran_build/build/liboai_zmqdevif.so" ]; then
    echo "ERROR: Duranta UE was not built with ZeroMQ support."
    exit 1
fi

if [ ! -f "Next_Generation_Node_B/zmq_channel_emulator/zmq_channel_emulator.py" ]; then
    echo "ERROR: ZeroMQ channel emulator configuration was not found. Run ./generate_configurations.sh first."
    exit 1
fi
mapfile -t UE_NUMBERS < <(./Next_Generation_Node_B/install_scripts/get_zmq_channel_emulator_config.sh --ues)
mapfile -t CELL_NUMBERS < <(./Next_Generation_Node_B/install_scripts/get_zmq_channel_emulator_config.sh --cells)
if [ ${#UE_NUMBERS[@]} -eq 0 ] || [ ${#CELL_NUMBERS[@]} -lt 2 ]; then
    echo "ERROR: The handover scenario requires at least one UE and two cells."
    echo "Run ./generate_configurations.sh --ues 1 --cells 1,2 before trying again."
    exit 1
fi

UE_NUMBERS_STR=$(
    IFS=,
    echo "${UE_NUMBERS[*]}"
)
CELL_NUMBERS_STR=$(
    IFS=,
    echo "${CELL_NUMBERS[*]}"
)

if [ "$USE_HANDOVER_XAPP" = "true" ] && { [ ! -f "Next_Generation_Node_B/configs/split_cu.yaml" ] || [ "$(yq eval '.e2.enable_cu_cp_e2 // false' Next_Generation_Node_B/configs/split_cu.yaml)" != "true" ] || [ "$(yq eval '.e2.e2sm_rc_enabled // false' Next_Generation_Node_B/configs/split_cu.yaml)" != "true" ]; }; then
    REGENERATE_CONFIGURATIONS=true
fi
if [ ! -f "$UE_DIRECTORY/configs/radio_type.txt" ] || [ "$(cat "$UE_DIRECTORY/configs/radio_type.txt")" != "ZMQ" ]; then
    REGENERATE_CONFIGURATIONS=true
fi
for UE_NUMBER in "${UE_NUMBERS[@]}"; do
    if [ ! -f "$UE_DIRECTORY/configs/ue${UE_NUMBER}.conf" ]; then
        REGENERATE_CONFIGURATIONS=true
    fi
done
if [ "$REGENERATE_CONFIGURATIONS" = "true" ]; then
    touch "$CONFIGURATION_PENDING"
    echo "Regenerating testbed configurations for the handover scenario..."
    ./generate_configurations.sh --ues "$UE_NUMBERS_STR" --cells "$CELL_NUMBERS_STR"
    rm -f "$CONFIGURATION_PENDING"
fi

if [ "$USE_DURANTA_UE" = "true" ]; then
    ./Next_Generation_Node_B/install_scripts/validate_zmq_channel_emulator_config.sh --channel-emulator-only --ues "$UE_NUMBERS_STR" --cells "$CELL_NUMBERS_STR"
else
    ./Next_Generation_Node_B/install_scripts/validate_zmq_channel_emulator_config.sh --ues "$UE_NUMBERS_STR" --cells "$CELL_NUMBERS_STR"
fi

if [ ! -f "Next_Generation_Node_B/configs/split_cu.yaml" ]; then
    echo "ERROR: The CU configuration was not found. Run ./generate_configurations.sh first."
    exit 1
fi
MOBILITY_CELL_COUNT=$(yq eval '.cu_cp.mobility.cells | length' Next_Generation_Node_B/configs/split_cu.yaml)
MEASUREMENT_HANDOVER=$(yq eval '.cu_cp.mobility.trigger_handover_from_measurements // false' Next_Generation_Node_B/configs/split_cu.yaml)
if [ "$MOBILITY_CELL_COUNT" != "${#CELL_NUMBERS[@]}" ] ||
    { [ "$USE_HANDOVER_XAPP" != "true" ] && [ "$MEASUREMENT_HANDOVER" != "true" ]; }; then
    echo "ERROR: Handover is not enabled in the CU configuration."
    echo "Please run ./generate_configurations.sh --ues $UE_NUMBERS_STR --cells $CELL_NUMBERS_STR before trying again."
    exit 1
fi
if [ "$USE_HANDOVER_XAPP" = "true" ] && {
    [ "$(yq eval '.e2.enable_cu_cp_e2 // false' Next_Generation_Node_B/configs/split_cu.yaml)" != "true" ] ||
        [ "$(yq eval '.e2.e2sm_rc_enabled // false' Next_Generation_Node_B/configs/split_cu.yaml)" != "true" ]
}; then
    echo "ERROR: E2SM-RC is not enabled in the CU configuration."
    exit 1
fi
for CELL_NUMBER in "${CELL_NUMBERS[@]}"; do
    if [ ! -f "Next_Generation_Node_B/configs/split_du${CELL_NUMBER}.yaml" ] || [ "$(yq eval '.gnb_du_id' "Next_Generation_Node_B/configs/split_du${CELL_NUMBER}.yaml")" != "$CELL_NUMBER" ]; then
        echo "ERROR: Configuration for DU $CELL_NUMBER was not found or does not match the requested cell."
        echo "Run ./generate_configurations.sh --ues $UE_NUMBERS_STR --cells $CELL_NUMBERS_STR before trying again."
        exit 1
    fi
done

HANDOVER_SCRIPTS_DIR="$PARENT_DIR/RAN_Intelligent_Controllers/Flexible-RIC/additional_scripts"
HANDOVER_XAPP_PID=""
CU_CONFIG_BACKUP=""
if [ "$USE_HANDOVER_XAPP" = "true" ] && [ ! -x "RAN_Intelligent_Controllers/Flexible-RIC/flexric/build/examples/xApp/c/handover/xapp_handover_trigger" ]; then
    echo "ERROR: Handover xApp was not found. Please run RAN_Intelligent_Controllers/Flexible-RIC/full_install.sh first."
    exit 1
fi

if [ "$SHOW_TERMINALS" = "true" ] && { [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; }; then
    echo "ERROR: Log terminals cannot be shown without a graphical display."
    exit 1
fi

sudo -v

# Stop all components and restore terminal settings on exit
trap '
    EXIT_STATUS=$?
    trap - EXIT SIGINT SIGTERM
    echo "#################################  STOPPING... #################################"
    if [ -n "${HANDOVER_XAPP_PID:-}" ] && kill -0 "$HANDOVER_XAPP_PID" 2>/dev/null; then
        kill "$HANDOVER_XAPP_PID" 2>/dev/null || true
        for _ in {1..10}; do
            kill -0 "$HANDOVER_XAPP_PID" 2>/dev/null || break
            sleep 0.2
        done
        if kill -0 "$HANDOVER_XAPP_PID" 2>/dev/null; then
            kill -KILL "$HANDOVER_XAPP_PID" 2>/dev/null || true
        fi
        wait "$HANDOVER_XAPP_PID" 2>/dev/null || true
    fi
    if [ "$USE_DURANTA_UE" = "true" ]; then
        "$UE_DIRECTORY/stop.sh" || true
    fi
    "$PARENT_DIR/Next_Generation_Node_B/stop.sh" || true
    if [ "$USE_FLEXRIC" = "true" ]; then
        "$PARENT_DIR/RAN_Intelligent_Controllers/Flexible-RIC/stop.sh" || true
    fi
    if [ -n "${CU_CONFIG_BACKUP:-}" ] && [ -f "$CU_CONFIG_BACKUP" ]; then
        cp "$CU_CONFIG_BACKUP" "$PARENT_DIR/Next_Generation_Node_B/configs/split_cu.yaml" || true
        rm -f "$CU_CONFIG_BACKUP"
    fi
    "$PARENT_DIR/5G_Core_Network/stop.sh" || true
    stty sane || true
    exit "$EXIT_STATUS"
' EXIT SIGINT SIGTERM

if [ "$USE_HANDOVER_XAPP" = "true" ]; then
    CU_CONFIG_BACKUP=$(mktemp /tmp/ocudu_handover_split_cu.XXXXXX.yaml)
    cp Next_Generation_Node_B/configs/split_cu.yaml "$CU_CONFIG_BACKUP"
    yq eval -i '
        .cu_cp.mobility.trigger_handover_from_measurements = false |
        .log.cu_level = "info" |
        .log.rrc_level = "info" |
        .log.f1ap_level = "info" |
        .log.ngap_level = "debug"
    ' Next_Generation_Node_B/configs/split_cu.yaml
fi

echo "Running 5G Core components..."
cd 5G_Core_Network
./run.sh
cd ..

if [ "$USE_FLEXRIC" = "true" ]; then
    echo
    echo "Running FlexRIC..."
    cd RAN_Intelligent_Controllers/Flexible-RIC
    ./run_background.sh
    if ./is_running.sh | grep -q "NOT_RUNNING"; then
        echo "ERROR: Could not start FlexRIC."
        exit 1
    fi
    cd "$PARENT_DIR"
fi

echo
echo -n "Waiting for AMF to be ready"
ATTEMPT=0
while ! ./5G_Core_Network/is_amf_ready.sh | grep -q "true"; do
    echo -n "."
    sleep 0.5
    ATTEMPT=$((ATTEMPT + 1))
    if [ $ATTEMPT -ge 120 ]; then
        echo
        echo "5G Core components did not start after 60 seconds, exiting..."
        exit 1
    fi
done
echo -e "\nAMF is ready."

echo
echo "Running CU and DUs..."
cd Next_Generation_Node_B
if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    ./install_scripts/run_zmq_channel_emulator.sh --gui
else
    ./install_scripts/run_zmq_channel_emulator.sh
fi
./run_background_split_cu.sh
stty sane || true
if [ "$SHOW_TERMINALS" = "true" ]; then
    nohup x-terminal-emulator -T "CU Log" -e bash -c "tail -f logs/split_cu_stdout.txt; exec bash" >/dev/null 2>&1 &
fi
for CELL_NUMBER in "${CELL_NUMBERS[@]}"; do
    ./run_background_split_du.sh "$CELL_NUMBER"
    stty sane || true
    if [ "$SHOW_TERMINALS" = "true" ]; then
        nohup x-terminal-emulator -T "DU $CELL_NUMBER Log" -e bash -c "tail -f logs/split_du${CELL_NUMBER}_stdout.txt; exec bash" >/dev/null 2>&1 &
    fi
done
cd ..

echo
echo "Running User Equipment..."
for UE_NUMBER in "${UE_NUMBERS[@]}"; do
    echo "Running UE $UE_NUMBER in background..."
    cd "$UE_DIRECTORY"
    ./run_background.sh "$UE_NUMBER"
    stty sane || true
    if [ "$SHOW_TERMINALS" = "true" ]; then
        nohup x-terminal-emulator -T "UE $UE_NUMBER Log" -e bash -c "tail -f logs/ue${UE_NUMBER}_stdout.txt; exec bash" >/dev/null 2>&1 &
    fi
    cd "$PARENT_DIR"
done

for UE_NUMBER in "${UE_NUMBERS[@]}"; do
    echo -n "Waiting for UE $UE_NUMBER to establish a PDU session"
    ATTEMPT=0
    while [ ! -f "$UE_DIRECTORY/logs/ue${UE_NUMBER}_stdout.txt" ] || ! grep -qaF "$UE_READY_MESSAGE" "$UE_DIRECTORY/logs/ue${UE_NUMBER}_stdout.txt"; do
        echo -n "."
        sleep 0.5
        ATTEMPT=$((ATTEMPT + 1))
        if [ $ATTEMPT -ge 240 ]; then
            echo
            echo "UE $UE_NUMBER did not establish a PDU session after 120 seconds, exiting..."
            exit 1
        fi
        if ! "$UE_DIRECTORY/is_running.sh" | grep -Eq "(^|[ (])ue${UE_NUMBER}([ )]|$)" || ! ./Next_Generation_Node_B/is_running.sh | grep -Eq '(^|[ (])cu([ )]|$)'; then
            echo
            echo "ERROR: The CU or UE $UE_NUMBER may not be running. Check the component logs."
            exit 1
        fi
        for CELL_NUMBER in "${CELL_NUMBERS[@]}"; do
            if ! ./Next_Generation_Node_B/is_running.sh | grep -Eq "(^|[ (])du${CELL_NUMBER}([ )]|$)"; then
                echo
                echo "ERROR: DU $CELL_NUMBER may not be running. Check the component logs."
                exit 1
            fi
        done
    done
    echo -e "\nUE $UE_NUMBER has established a PDU session."
done

if [ "$USE_HANDOVER_XAPP" = "true" ]; then
    HANDOVER_XAPP_LOG="$PARENT_DIR/RAN_Intelligent_Controllers/Flexible-RIC/logs/xapp_handover_trigger_stdout.txt"
    mkdir -p "$(dirname "$HANDOVER_XAPP_LOG")"
    "$HANDOVER_SCRIPTS_DIR/run_xapp_handover_trigger.sh" >"$HANDOVER_XAPP_LOG" 2>&1 &
    HANDOVER_XAPP_PID=$!
    ATTEMPT=0
    until ss -ltnH 'sport = :49160' | grep -q .; do
        if ! kill -0 "$HANDOVER_XAPP_PID" 2>/dev/null; then
            echo "ERROR: Could not start the handover xApp."
            tail -n 10 "$HANDOVER_XAPP_LOG"
            exit 1
        fi
        sleep 0.2
        ATTEMPT=$((ATTEMPT + 1))
        if [ "$ATTEMPT" -ge 50 ]; then
            echo "ERROR: Handover xApp did not become ready after 10 seconds."
            tail -n 10 "$HANDOVER_XAPP_LOG"
            exit 1
        fi
    done
fi

echo
echo "Successfully started the handover scenario."
echo
./is_running.sh

if [ "$USE_HANDOVER_XAPP" = "true" ]; then
    GUIDE_HANDOVER_CHANNEL=true "$HANDOVER_SCRIPTS_DIR/run_interactive_handover.sh" --ran ocudu
else
    echo "Waiting for user to terminate the script (press Ctrl+C to exit)..."
    while true; do
        sleep 10
    done
fi

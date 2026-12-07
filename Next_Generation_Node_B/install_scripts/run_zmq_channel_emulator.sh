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

ZMQ_CHANNEL_EMULATOR_READY_TIMEOUT=30
GUI=false
HTTP_BIND=${ZMQ_CHANNEL_EMULATOR_HTTP_BIND:-127.0.0.1}
HTTP_PORT=${ZMQ_CHANNEL_EMULATOR_HTTP_PORT:-49161}

# Script directory from the called path, including symlinks
SCRIPT_DIR="$(cd "$(dirname "$0")" >/dev/null 2>&1 && pwd)"
PARENT_DIR="$(dirname "$SCRIPT_DIR")"

if [ "$EUID" -eq 0 ] && [ -n "$SUDO_USER" ] && [ "$SUDO_USER" != "root" ]; then
    exec sudo -u "$SUDO_USER" env ZMQ_CHANNEL_EMULATOR_HTTP_BIND="$HTTP_BIND" ZMQ_CHANNEL_EMULATOR_HTTP_PORT="$HTTP_PORT" "$SCRIPT_DIR/$(basename "$0")" "$@"
fi

usage() {
    echo "Usage: $0 [--gui [true|false]] [--http-bind ADDRESS] [--http-port PORT]"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
    -h | --help)
        usage
        exit 0
        ;;
    --gui)
        GUI=true
        if [ "$#" -gt 1 ] && [[ "$2" != -* ]]; then
            if [[ "$2" != true && "$2" != false ]]; then
                echo "ERROR: --gui accepts optional true or false."
                exit 1
            fi
            GUI=$2
            shift
        fi
        shift
        ;;
    --http-bind)
        if [ "$#" -lt 2 ]; then
            echo "ERROR: --http-bind requires an IPv4 address."
            exit 1
        fi
        HTTP_BIND=$2
        shift 2
        ;;
    --http-port)
        if [ "$#" -lt 2 ]; then
            echo "ERROR: --http-port requires a port number."
            exit 1
        fi
        HTTP_PORT=$2
        shift 2
        ;;
    *)
        echo "ERROR: Unknown argument: $1"
        usage
        exit 1
        ;;
    esac
done

if ! [[ "$HTTP_PORT" =~ ^[0-9]{1,5}$ ]] || ((10#$HTTP_PORT < 1 || 10#$HTTP_PORT > 65535)); then
    echo "ERROR: The HTTP port must be between 1 and 65535."
    exit 1
fi
HTTP_PORT=$((10#$HTTP_PORT))

GET_CONFIG="$PARENT_DIR/install_scripts/get_zmq_channel_emulator_config.sh"
CHANNEL_EMULATOR_FILE=$("$GET_CONFIG" --channel-emulator-file)
CHANNEL_EMULATOR_LOG="$PARENT_DIR/logs/zmq_channel_emulator.log"
CHANNEL_EMULATOR_STARTED=false
HTTP_CONTROL=true
if [ "$(basename "$(readlink -f "$CHANNEL_EMULATOR_FILE")")" = "multi_ue_scenario.py" ]; then
    HTTP_CONTROL=false
fi

if [ -z "$("$GET_CONFIG" --pids)" ]; then
    "$PARENT_DIR/install_scripts/validate_zmq_channel_emulator_config.sh" --channel-emulator-only

    mkdir -p "$PARENT_DIR/logs"
    >"$CHANNEL_EMULATOR_LOG"
    echo "Starting ZeroMQ Channel Emulator..."
    if [ "$HTTP_CONTROL" = "true" ]; then
        nohup python3 "$CHANNEL_EMULATOR_FILE" --gui "$GUI" --http-bind "$HTTP_BIND" --http-port "$HTTP_PORT" >"$CHANNEL_EMULATOR_LOG" 2>&1 &
    elif [ "$GUI" = "true" ]; then
        nohup python3 "$CHANNEL_EMULATOR_FILE" >"$CHANNEL_EMULATOR_LOG" 2>&1 &
    else
        # The OCUDU broker requires Qt
        QT_QPA_PLATFORM=offscreen nohup python3 "$CHANNEL_EMULATOR_FILE" >"$CHANNEL_EMULATOR_LOG" 2>&1 &
    fi
    CHANNEL_EMULATOR_PID=$!
    sleep 2
    if ! kill -0 "$CHANNEL_EMULATOR_PID" 2>/dev/null; then
        echo "ZeroMQ Channel Emulator failed to start. Recent log output:"
        tail -n 80 "$CHANNEL_EMULATOR_LOG" 2>/dev/null || true
        exit 1
    fi
    CHANNEL_EMULATOR_STARTED=true
elif [ "$GUI" = "true" ]; then
    echo "The ZeroMQ Channel Emulator is already running. To change its startup options, run $PARENT_DIR/install_scripts/stop_zmq_channel_emulator.sh first."
fi

mapfile -t REQUIRED_PORTS < <("$GET_CONFIG" --listen-ports)
if [ ${#REQUIRED_PORTS[@]} -eq 0 ]; then
    echo "ERROR: ZeroMQ Channel Emulator configuration does not contain any listening ports."
    exit 1
fi

if ! command -v ss >/dev/null 2>&1 && ! command -v netstat >/dev/null 2>&1; then
    echo "ERROR: Either ss or netstat is required to check the ZeroMQ Channel Emulator sockets."
    exit 1
fi

if [ "$CHANNEL_EMULATOR_STARTED" = "true" ]; then
    echo "Expected ZeroMQ Channel Emulator listening ports: ${REQUIRED_PORTS[*]}"
    echo -n "Waiting for ZeroMQ Channel Emulator sockets"
fi
ATTEMPT=0
while true; do
    ALL_READY=true
    for PORT in "${REQUIRED_PORTS[@]}"; do
        if command -v ss >/dev/null 2>&1; then
            if ! ss -ltnH | awk '{ print $4 }' | grep -Eq "[:.]${PORT}$"; then
                ALL_READY=false
                break
            fi
        elif ! netstat -ltn | awk '{ print $4 }' | grep -Eq "[:.]${PORT}$"; then
            ALL_READY=false
            break
        fi
    done
    if [ "$CHANNEL_EMULATOR_STARTED" = "true" ] && [ "$HTTP_CONTROL" = "true" ] && ! grep -q '^ZeroMQ Channel Emulator HTTP' "$CHANNEL_EMULATOR_LOG"; then
        ALL_READY=false
    fi

    if [ "$ALL_READY" = "true" ]; then
        if [ "$CHANNEL_EMULATOR_STARTED" = "true" ]; then
            echo
        fi
        break
    fi
    if [ -z "$("$GET_CONFIG" --pids)" ]; then
        if [ "$CHANNEL_EMULATOR_STARTED" = "true" ]; then
            echo
        fi
        echo "ZeroMQ Channel Emulator stopped before opening its sockets. Recent log output:"
        tail -n 80 "$CHANNEL_EMULATOR_LOG" 2>/dev/null || true
        exit 1
    fi

    if [ "$CHANNEL_EMULATOR_STARTED" = "true" ]; then
        echo -n "."
    fi
    sleep 1
    ATTEMPT=$((ATTEMPT + 1))
    if [ "$ATTEMPT" -ge "$ZMQ_CHANNEL_EMULATOR_READY_TIMEOUT" ]; then
        if [ "$CHANNEL_EMULATOR_STARTED" = "true" ]; then
            echo
        fi
        echo "ZeroMQ Channel Emulator sockets did not become ready after $ZMQ_CHANNEL_EMULATOR_READY_TIMEOUT seconds."
        echo "Recent log output:"
        tail -n 80 "$CHANNEL_EMULATOR_LOG" 2>/dev/null || true
        exit 1
    fi
done

if [ "$CHANNEL_EMULATOR_STARTED" = "true" ] && [ "$HTTP_CONTROL" = "true" ]; then
    grep -E '^(Use HTTP control|ZeroMQ Channel Emulator HTTP)' "$CHANNEL_EMULATOR_LOG"
fi

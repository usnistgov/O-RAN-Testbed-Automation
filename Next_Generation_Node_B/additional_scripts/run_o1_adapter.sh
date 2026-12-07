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

CURRENT_DIR=$(pwd)
SCRIPT_DIR=$(dirname "$(realpath "$0")")
PARENT_DIR=$(dirname "$SCRIPT_DIR")
CREDENTIALS_FILE="$PARENT_DIR/netconf_credentials.json"

usage() {
    echo "Usage: $0 [gnb|cu|cucp|cuup|du|ru]"
    echo "    Optionally specify the NETCONF configuration profile to load (default: gnb)"
    echo "    Default NETCONF username: netconf"
    echo "    Credentials generated on first use: $CREDENTIALS_FILE"
    echo "    To use your own login, please set both NETCONF_SSH_USERNAME and NETCONF_SSH_PASSWORD."
    echo "    For more information, see https://gitlab.com/ocudu/ocudu_elements/ocudu_oran_apps/ocudu_netconf#run-netopeer2-server-as-standalone-container"
}

if [ "$#" -gt 1 ]; then
    usage
    exit 1
fi

if [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
    usage
    exit 0
fi

NETCONF_CONFIG_PROFILE="${1:-gnb}"
case "$NETCONF_CONFIG_PROFILE" in
gnb | cu | cucp | cuup | du | ru) ;;
*)
    usage >&2
    exit 1
    ;;
esac
if [ "${NETCONF_SSH_USERNAME:+set}" != "${NETCONF_SSH_PASSWORD:+set}" ]; then
    echo "ERROR: Please supply both NETCONF_SSH_USERNAME and NETCONF_SSH_PASSWORD, or neither." >&2
    exit 1
fi

cd "$SCRIPT_DIR"

# Check if docker is accessible from the current user, and if not, repair its permissions
if [ -z "$FIXED_DOCKER_PERMS" ]; then
    if ! OUTPUT=$(docker info 2>&1); then
        if echo "$OUTPUT" | grep -qiE 'permission denied|cannot connect to the docker daemon'; then
            echo "Docker permissions will repair on reboot."
            sudo groupadd -f docker
            if [ -n "$SUDO_USER" ]; then
                sudo usermod -aG docker "${SUDO_USER:-root}"
            else
                sudo usermod -aG docker "${USER:-root}"
            fi
            # Rather than requiring a reboot to apply docker permissions, set the docker group and re-run the parent script
            export FIXED_DOCKER_PERMS=1
            if ! command -v sg &>/dev/null; then
                echo
                echo "WARNING: Could not find set group (sg) command, docker may fail without sudo until the system reboots."
                echo
            else
                exec sg docker -c "$(printf '%q ' "$CURRENT_DIR/$0" "$@")"
            fi
        fi
    fi
fi

cd "$PARENT_DIR"

if ! docker image inspect ocudu-netconf/ocudu-netconf:latest >/dev/null 2>&1; then
    echo "Docker image 'ocudu-netconf/ocudu-netconf:latest' not found. Please run ./install_o1_adapter.sh first."
    exit 1
fi

if [ ! -x ocudu_o1_adapter/venv/bin/python3 ]; then
    echo "ERROR: OCUDU O1 adapter is not installed. Please run ./install_o1_adapter.sh first."
    exit 1
fi

WS_ARGS=()
case "$NETCONF_CONFIG_PROFILE" in
gnb) RAN_CONFIG=configs/gnb.yaml ;;
cu) RAN_CONFIG=configs/split_cu.yaml ;;
du)
    DU_CONFIGS=(configs/split_du*.yaml)
    if [ "${#DU_CONFIGS[@]}" -gt 1 ]; then
        echo "ERROR: More than one DU configuration found. Please run the adapter with --ws_host for the intended DU." >&2
        exit 1
    fi
    RAN_CONFIG=${DU_CONFIGS[0]}
    ;;
*) RAN_CONFIG="" ;;
esac
if [ -f "$RAN_CONFIG" ]; then
    WS_HOST=$(yq -r '.remote_control.bind_addr // "127.0.0.1"' "$RAN_CONFIG")
    WS_PORT=$(yq -r '.remote_control.port // 8001' "$RAN_CONFIG")
    [ "$WS_HOST" != "0.0.0.0" ] || WS_HOST=127.0.0.1
    WS_ARGS=(--ws_host "$WS_HOST" --ws_port "$WS_PORT")
fi

if docker container inspect ocudu_netconf >/dev/null 2>&1; then
    echo "ERROR: Container 'ocudu_netconf' already exists. Please stop it before starting the O1 adapter."
    exit 1
fi
if ss -H -tln '( sport = :830 or sport = :5000 )' | grep -q .; then
    echo "ERROR: Host port 830 or 5000 is already in use. Please stop the conflicting service first."
    exit 1
fi

if [ -z "$NETCONF_SSH_USERNAME" ]; then
    if [ ! -f "$CREDENTIALS_FILE" ]; then
        (
            set -o pipefail
            TEMP_FILE=$(mktemp "$CREDENTIALS_FILE.XXXXXX")
            trap 'rm -f "$TEMP_FILE"' EXIT
            openssl rand -hex 32 | jq -Re '{username: "netconf", password: .}' >"$TEMP_FILE"
            ln "$TEMP_FILE" "$CREDENTIALS_FILE" || [ -f "$CREDENTIALS_FILE" ]
        )
    fi
    if ! NETCONF_SSH_USERNAME=$(jq -er '.username | strings | select(length > 0)' "$CREDENTIALS_FILE") ||
        ! NETCONF_SSH_PASSWORD=$(jq -er '.password | strings | select(length > 0)' "$CREDENTIALS_FILE"); then
        echo "ERROR: Could not read the NETCONF credentials from $CREDENTIALS_FILE." >&2
        exit 1
    fi
    export NETCONF_SSH_USERNAME NETCONF_SSH_PASSWORD
fi

cd ocudu_netconf
MOUNT_ARGS=()
CONFIG_ARGS=()
if [ -f default_config.xml ]; then
    MOUNT_ARGS=(-v "$PWD/default_config.xml:/config/default_config.xml:ro")
    CONFIG_ARGS=(--custom-config /config/default_config.xml)
fi
echo "Starting OCUDU Netconf with '$NETCONF_CONFIG_PROFILE' configuration profile..."
CONTAINER_ID=$(docker run -d --name ocudu_netconf -p 830:830 -e NETCONF_SSH_USERNAME -e NETCONF_SSH_PASSWORD "${MOUNT_ARGS[@]}" ocudu-netconf/ocudu-netconf:latest --config "$NETCONF_CONFIG_PROFILE" "${CONFIG_ARGS[@]}")
cleanup() {
    if [ -n "${ADAPTER_PID:-}" ]; then
        kill "$ADAPTER_PID" 2>/dev/null || true
        wait "$ADAPTER_PID" 2>/dev/null || true
    fi
    docker rm -f "$CONTAINER_ID" >/dev/null 2>&1 || true
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "Waiting for the NETCONF SSH server..."
DEADLINE=$((SECONDS + 90))
until { IFS= read -r -t 2 SSH_BANNER </dev/tcp/127.0.0.1/830 && [[ "$SSH_BANNER" == SSH-2.0-* ]]; } 2>/dev/null; do
    if [ "$(docker inspect -f '{{.State.Running}}' "$CONTAINER_ID")" != true ] || [ "$SECONDS" -ge "$DEADLINE" ]; then
        echo "ERROR: The NETCONF SSH server did not become ready on port 830." >&2
        exit 1
    fi
    sleep 1
done

echo "Starting OCUDU O1 Adapter..."
cd "$PARENT_DIR/ocudu_o1_adapter"
mkdir -p ../logs

"$PWD/venv/bin/python3" src/o1_adapter.py --profile "$NETCONF_CONFIG_PROFILE" "${WS_ARGS[@]}" --netconf_username "$NETCONF_SSH_USERNAME" --netconf_password_file <(printf '%s' "$NETCONF_SSH_PASSWORD") > >(tee ../logs/o1_adapter_stdout.txt) 2>&1 &
ADAPTER_PID=$!
(EXIT_STATUS=$(docker wait "$CONTAINER_ID") && exit "$EXIT_STATUS") &
wait -n "$ADAPTER_PID" "$!"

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

SCRIPT_DIR=$(dirname "$(realpath "$0")")
PARENT_DIR=$(dirname "$SCRIPT_DIR")
cd "$PARENT_DIR"

MONGODB_PORT=27017

if [ -f /etc/mongod.conf ]; then
    CONFIG_FILE="/etc/mongod.conf"
elif [ -f /etc/mongod/mongod.conf ]; then
    CONFIG_FILE="/etc/mongod/mongod.conf"
else
    echo "MongoDB configuration file not found. Expected /etc/mongod.conf or /etc/mongod/mongod.conf."
    exit 1
fi

wait_for_mongodb() {
    local ATTEMPT
    for ATTEMPT in {1..30}; do
        if command -v mongosh >/dev/null 2>&1; then
            if mongosh --host 127.0.0.1 --port "$MONGODB_PORT" --quiet --eval 'quit(db.adminCommand({ ping: 1 }).ok ? 0 : 1)' admin >/dev/null 2>&1; then
                return 0
            fi
        elif command -v mongo >/dev/null 2>&1; then
            if mongo --host 127.0.0.1 --port "$MONGODB_PORT" --quiet --eval 'quit(db.adminCommand({ ping: 1 }).ok ? 0 : 1)' admin >/dev/null 2>&1; then
                return 0
            fi
        elif sudo pgrep -x "mongod" >/dev/null 2>&1; then
            return 0
        fi
        sleep 1
    done

    echo "MongoDB did not become ready on 127.0.0.1:${MONGODB_PORT}."
    return 1
}

# Ensure the mongodb group and user exist and have the correct ownership
if ! getent group mongodb >/dev/null 2>&1; then
    sudo groupadd mongodb
fi
if ! getent passwd mongodb >/dev/null 2>&1; then
    sudo useradd -r -M -d /var/lib/mongodb -s /bin/false -g mongodb mongodb
fi
sudo mkdir -p /var/lib/mongodb /var/log/mongodb
sudo chown --recursive mongodb:mongodb /var/lib/mongodb /var/log/mongodb

# If MongoDB is not running remove previous Unix socket from /tmp
remove_previous_mongodb_socket() {
    if [ -S "/tmp/mongodb-${MONGODB_PORT}.sock" ] && ! sudo pgrep -x "mongod" >/dev/null 2>&1; then
        sudo rm -f -- "/tmp/mongodb-${MONGODB_PORT}.sock"
    fi
}

# Detect if systemctl is available
USE_SYSTEMCTL=false
if command -v systemctl >/dev/null 2>&1; then
    if [ "$(cat /proc/1/comm 2>/dev/null)" = "systemd" ]; then
        OUTPUT="$(systemctl 2>&1 || true)"
        if echo "$OUTPUT" | grep -qiE 'not supported|System has not been booted with systemd'; then
            echo "Detected systemctl is not supported. Using background processes instead."
        elif systemctl list-units >/dev/null 2>&1 || systemctl is-system-running --quiet >/dev/null 2>&1; then
            USE_SYSTEMCTL=true
        fi
    fi
fi

if [[ "$USE_SYSTEMCTL" == "true" ]]; then
    # Point mongodb to the correct configuration file
    sudo sed -i "s|ExecStart=/usr/bin/mongod --config .*|ExecStart=/usr/bin/mongod --config $CONFIG_FILE|" /lib/systemd/system/mongod.service
    sudo systemctl daemon-reload

    echo "Checking MongoDB service..."
    if ! sudo systemctl is-active --quiet mongod; then
        remove_previous_mongodb_socket # Remove any stale socket
        # if pgrep -f "[m]ongod" >/dev/null; then
        #     echo "Stopping existing MongoDB process..."
        #     sudo pkill -f "[m]ongod"
        #     sleep 3
        # fi
        echo "Starting MongoDB service..."
        if ! sudo systemctl start mongod; then
            echo "ERROR: Failed to start MongoDB service."
            exit 1
        fi
    fi

    if ! sudo systemctl is-enabled --quiet mongod; then
        echo "Enabling MongoDB service to start on boot..."
        sudo systemctl enable mongod
    fi
else
    if ! sudo pgrep -x "mongod" -a >/dev/null; then
        echo "MongoDB is not running."
        # First ensure that the service is not running and is disabled
        if command -v systemctl &>/dev/null; then
            sudo systemctl stop mongod &>/dev/null
            sudo systemctl disable mongod &>/dev/null
        fi

        echo "Starting MongoDB service..."
        remove_previous_mongodb_socket # Remove any stale socket
        if ! sudo mongod --config "$CONFIG_FILE" --fork; then
            echo "ERROR: Failed to start MongoDB service."
            exit 1
        fi
    fi
fi

wait_for_mongodb

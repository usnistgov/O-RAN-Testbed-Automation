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
cd "$(dirname "$SCRIPT_DIR")"

# Exit immediately if a command fails
set -e

# Function to wait for pods to be in a running state across multiple namespaces
wait_for_all_pods_running() {
    local NAMESPACES=("$@")
    local ALL_PODS_RUNNING=0
    local PODS_AND_JOBS KONG_POD KONG_NEEDS_BOOTSTRAP
    local KONG_BOOTSTRAP_POD=""

    echo "Initiating wait for all pods to be in 'Running' or 'Completed' state across specified namespaces."

    while [ $ALL_PODS_RUNNING -eq 0 ]; do
        echo
        kubectl get pods -A || true
        ALL_PODS_RUNNING=1
        KONG_POD=""
        for NAMESPACE in "${NAMESPACES[@]}"; do
            if ! PODS_AND_JOBS=$(kubectl get pods,jobs -n "$NAMESPACE" -o json); then
                echo "Could not check Pods and Jobs in $NAMESPACE. Retrying..."
                ALL_PODS_RUNNING=0
                break
            fi

            if [ "$NAMESPACE" = nonrtric ]; then
                KONG_POD=$(jq -r '
                    first(.items[] | select(.kind == "Pod" and .metadata.deletionTimestamp == null)
                        | select(.metadata.name | startswith("oran-nonrtric-kong-"))
                        | select(any(.status.initContainerStatuses[]?; .name == "wait-for-db" and .ready == false))
                        | .metadata.name) // ""
                ' <<<"$PODS_AND_JOBS")

                # Check if Kong requires database initialization
                KONG_NEEDS_BOOTSTRAP=$(jq -r --arg pod "$KONG_POD" '
                    any(.items[] | select(.kind == "Pod" and .metadata.name == $pod); any(.status.initContainerStatuses[]?; .name == "wait-for-db" and .state.running != null))
                    and all(.items[] | select(.kind == "Job" and (.metadata.name | startswith("oran-nonrtric-kong-"))); any(.status.conditions[]?; .type == "Failed" and .status == "True"))
                ' <<<"$PODS_AND_JOBS")

                if [ -n "$KONG_POD" ] && [ "$KONG_POD" != "$KONG_BOOTSTRAP_POD" ] && [ "$KONG_NEEDS_BOOTSTRAP" = true ]; then
                    KONG_BOOTSTRAP_POD="$KONG_POD"
                    echo "Attempting to bootstrap the Kong database..."
                    kubectl exec -n nonrtric -c wait-for-db "$KONG_POD" -- kong migrations bootstrap || true
                fi
            fi

            if ! jq -e --arg namespace "$NAMESPACE" '
                [.items[] | select(.metadata.deletionTimestamp == null)] as $items
                | ($namespace == "nonrtric" and any($items[];
                    .kind == "Pod" and (.metadata.name | startswith("oran-nonrtric-kong-"))
                    and any(.status.conditions[]?; .type == "Ready" and .status == "True")
                    and any(.status.initContainerStatuses[]?; .name == "wait-for-db" and .state.terminated.exitCode == 0))) as $kong_ready
                | INDEX($items[] | select(.kind == "Job") | select(any(.status.conditions[]?;
                    .type == "Complete" and .status == "True")
                    or ($kong_ready and .metadata.name == "oran-nonrtric-kong-init-migrations"
                        and any(.status.conditions[]?; .type == "Failed" and .status == "True")));
                    .metadata.uid) as $ready_jobs
                | ($namespace == "kube-flannel" or any($items[]; .kind == "Pod" and .status.phase == "Running"))
                and all($items[];
                    if .kind == "Job" then
                        $ready_jobs[.metadata.uid] != null
                    elif .status.phase == "Failed" then
                        any(.metadata.ownerReferences[]?; .kind == "Job" and .controller == true and $ready_jobs[.uid] != null)
                    else
                        .status.phase == "Succeeded" or
                        (.status.phase == "Running" and any(.status.conditions[]?; .type == "Ready" and .status == "True"))
                    end)
            ' >/dev/null <<<"$PODS_AND_JOBS"; then
                if kubectl describe nodes | grep Taints | grep disk-pressure &>/dev/null; then
                    sudo ./install_scripts/handle_disk_pressure_taint.sh
                fi
                echo "Some Pods in $NAMESPACE are not yet ready. Please be patient."
                ALL_PODS_RUNNING=0
                break
            fi
        done
        if [ "$ALL_PODS_RUNNING" -eq 1 ]; then
            echo "All Pods are ready or completed across the specified namespaces."
            break
        fi

        if [ -n "$KONG_POD" ]; then
            echo "    Press \"b\" to bootstrap/initialize the Kong database with the necessary schema and configurations."
        fi
        echo "    Press \"k\" to start the interactive k9s pod manager (then use Ctrl+C to return to this script)."

        read -t 5 -n 1 KEY || true
        if [ "$KEY" == "k" ]; then
            K9S_SCRIPT_PATH="$(dirname "$SCRIPT_DIR")/./start_k9s.sh"
            trap '' SIGINT
            sudo k9s -A || exec "$K9S_SCRIPT_PATH" || true
            echo
            echo "Resuming parent script (ignoring Ctrl+C input for 8 seconds)..."
            sleep 8
            trap - SIGINT
            echo "Resumed parent script."

        elif [ "$KEY" = b ] && [ -n "$KONG_POD" ]; then
            echo
            echo "Attempting to bootstrap the Kong database..."
            kubectl exec -n nonrtric -c wait-for-db "$KONG_POD" -- kong migrations bootstrap || true
            sleep 8

        elif [ ! -z "$KEY" ]; then
            sleep 5
        fi

        # Check if the API server is not up, and wait for that first
        if ! kubectl get --raw="/api/v1/namespaces/kube-system/pods" >/dev/null 2>&1; then
            sudo ./install_scripts/wait_for_kubectl.sh
        fi
    done
}

# Remaining taints may prevent the RIC components from initializing
# Check for remaining taints with: kubectl describe nodes | grep Taints
KUBEVERSION=$(kubectl version | awk '/Server Version:/ {print $3}' | sed 's/v//')
if [[ ${KUBEVERSION} == 1.28.* ]]; then
    echo "Attempting to remove any remaining taints from control-plane..."
    kubectl taint nodes --all node-role.kubernetes.io/control-plane- || true
else
    echo "Attempting to remove any remaining taints from master..."
    kubectl taint nodes --all node-role.kubernetes.io/master- || true
fi

# Wait for essential system pods and RIC components to be ready
echo "Waiting for essential system pods and RIC components to be ready..."

if [ "$1" = --simulators-only ]; then
    wait_for_all_pods_running "kube-flannel" "nonrtric"
    NAMESPACES=("nonrtric")
else
    wait_for_all_pods_running "kube-flannel" "nonrtric" "onap" "smo" "openebs" "strimzi-system"
    NAMESPACES=("nonrtric" "onap" "smo")
fi

# Remove completed pods as they are no longer needed
for NAMESPACE in "${NAMESPACES[@]}"; do
    kubectl get pods -n $NAMESPACE --no-headers | grep 'Completed' | awk '{print $1}' | while read POD_NAME; do
        echo "Cleaning up completed pod $POD_NAME in namespace $NAMESPACE..."
        kubectl delete pod $POD_NAME -n $NAMESPACE
    done
done

echo "All required pods are now running."

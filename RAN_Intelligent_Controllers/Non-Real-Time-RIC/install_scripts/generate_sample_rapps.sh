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

# Exit immediately on command or pipeline failure
set -e
set -o pipefail

SCRIPT_DIR=$(dirname "$(realpath "$0")")
PARENT_DIR=$(dirname "$SCRIPT_DIR")
cd "$PARENT_DIR"

INTERFACE=$(ip -4 route show default | awk 'NR == 1 {print $5}')
HOST_IP=$(ip -o -4 addr show dev "$INTERFACE" scope global | awk 'NR == 1 {split($4, ADDRESS, "/"); print ADDRESS[1]}')
if [ -z "$HOST_IP" ]; then
    echo "ERROR: No IPv4 address on the default network interface." >&2
    exit 1
fi

# Start with the pinned templates so addresses can be regenerated
WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT
git -C "$PARENT_DIR/rappmanager" archive HEAD sample-rapp-generator scripts/install/patch-sample-rapps.sh | tar -x -C "$WORK_DIR"
cd "$WORK_DIR/scripts/install"
echo "Patching sample rApps..."
CHART_REPO_GET_URI="http://$HOST_IP:18080" CHART_REPO_POST_URI="http://$HOST_IP:18080/api/charts" ./patch-sample-rapps.sh -i "$HOST_IP" -p 18080

cd "$WORK_DIR/sample-rapp-generator"
GENERATOR_DIR="$PARENT_DIR/install_patch_files/rappmanager/sample-rapp-generator"
git apply "$GENERATOR_DIR/sample-ics.patch"
mkdir -p "$PARENT_DIR/rApps"
RAPPS=("rapp-hello-world" "rapp-hello-world-sme-invoker" "rapp-kserve" "rapp-sample-ics-consumer" "rapp-sample-ics-producer" "rapp-simple-ics-consumer" "rapp-simple-ics-producer" "rapp-all")

# Iterate over each rApp
for RAPP in "${RAPPS[@]}"; do
    if [ -d "$RAPP" ]; then
        echo
        echo "Configuring then generating ${RAPP} rApp binary (${RAPP}.csar)..."
        CHART=""
        if [[ "$RAPP" = rapp-sample-ics-producer || "$RAPP" = rapp-sample-ics-consumer ]]; then
            ROLE=${RAPP##*-}
            CHART="$RAPP/Artifacts/Deployment/HELM/ics-$ROLE"
            DME="$RAPP/Files/Dme"
            cp "$GENERATOR_DIR/sample-ics-kafka.yaml" "$CHART/templates/"
            yq -i '.version = "0.1.1"' "$CHART/Chart.yaml"
            yq -i '.kafka = {"host":"onap-strimzi-kafka-bootstrap.onap.svc","port":9093,"topic":"oran-testbed-sample-ics"}' "$CHART/values.yaml"
            yq -p json -o json -i '(.elements[].properties.chart) |= (.namespace = "onap" | .chartId.version = "0.1.1")' "$RAPP/Files/Acm/instances/k8s-instance.json"
            sed -i 's/-0\.1\.0\.tgz/-0.1.1.tgz/g' "$RAPP/Definitions/asd.yaml" "$RAPP/asd.mf"
            # Keep type1 for the published images; the job supplies the broker and topic
            yq -p json -o json -i 'del(.info_job_data_schema.topic, .info_job_data_schema.bootStrapServers)' "$DME/${ROLE}infotypes/type1.json"
            if [ "$ROLE" = producer ]; then
                yq -p json -o json -i '
                    .info_producer_supervision_callback_url = "http://kafka-producer.onap.svc:8080/producer/supervision" |
                    .info_job_callback_url = "http://kafka-producer.onap.svc:8080/producer/job"
                ' "$DME/infoproducers/ics-sample-producer.json"
            else
                yq -p json -o json -i '
                    .job_owner = "oran-testbed-sample-ics" |
                    .job_definition.deliveryInfo = {"topic":"oran-testbed-sample-ics","bootStrapServers":"onap-strimzi-kafka-bootstrap.onap.svc:9093"} |
                    .job_result_uri = "http://kafka-consumer.onap.svc:8081/consumer/job/ics-sample-consumer" |
                    del(.status_notification_uri)
                ' "$DME/infoconsumers/ics-sample-consumer.json"
            fi
        elif [[ "$RAPP" = rapp-simple-ics-producer || "$RAPP" = rapp-simple-ics-consumer ]]; then
            ROLE=${RAPP##*-}
            CHART="$RAPP/Artifacts/Deployment/HELM/ics-$ROLE"
            INSTANCES="$RAPP/Files/Acm/instances"
            # Keep the upstream HTTP actions available in k8s-instance
            jq -e '.elements |= with_entries(select(.value.properties.chart != null)) | select(.elements | length > 0)' \
                "$INSTANCES/k8s-instance.json" >"$INSTANCES/workload-instance.json"
            printf '\nSource: Files/Acm/instances/workload-instance.json\n' >>"$RAPP/asd.mf"
        fi
        if [ -n "$CHART" ]; then
            # Keep the chart checksum stable across sample generation runs
            CHART_VERSION=$(yq -er '.version' "$CHART/Chart.yaml")
            helm lint "$CHART"
            tar --format=ustar --sort=name --mtime=@0 --owner=0 --group=0 --mode='u+rwX,go=rX' \
                -C "$(dirname "$CHART")" -cf - "ics-$ROLE" | gzip -n >"$CHART-$CHART_VERSION.tgz"
            mv "$CHART" "$WORK_DIR/$RAPP-chart"
        fi
        bash "$GENERATOR_DIR/generate.sh" "$RAPP"
        echo "Moving rApp binary to rApps directory..."
        cp "${RAPP}.csar" "$PARENT_DIR/rApps"
    else
        echo "Could not find rappmanager/sample-rapp-generator/${RAPP}, skipping."
    fi
done

echo
echo "Successfully generated sample rApp binaries."

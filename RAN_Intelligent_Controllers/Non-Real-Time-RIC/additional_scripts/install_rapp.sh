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

# Exit immediately on command or pipeline failure
set -e
set -o pipefail

SCRIPT_DIR=$(dirname "$(realpath "$0")")
PARENT_DIR=$(dirname "$SCRIPT_DIR")
UUID_PATTERN='^[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$'

usage() {
    echo "Usage: $0 [PACKAGE.csar [PAYLOAD.json]]"
    echo "       $0 --status [RAPP_ID]"
    echo "       $0 --deploy RAPP_ID INSTANCE_ID"
    echo "       $0 --undeploy RAPP_ID INSTANCE_ID"
    echo "       $0 --remove RAPP_ID [INSTANCE_ID]"
}

case "$1" in
-h | --help)
    usage
    exit 0
    ;;
--status)
    if [ "$#" -gt 2 ]; then
        usage >&2
        exit 1
    fi
    ;;
--deploy | --undeploy | --remove)
    if [ "$#" -ne 3 ] && { [ "$1" != --remove ] || [ "$#" -ne 2 ]; }; then
        usage >&2
        exit 1
    fi
    if [[ ! "$2" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ || ("$#" -eq 3 && ! "$3" =~ $UUID_PATTERN) ]]; then
        echo "ERROR: Invalid rApp name or instance UUID." >&2
        exit 1
    fi
    ;;
-*)
    usage >&2
    exit 1
    ;;
*)
    if [ "$#" -gt 2 ]; then
        usage >&2
        exit 1
    fi
    ;;
esac

if ! command -v jq &>/dev/null; then
    echo "ERROR: jq is required." >&2
    exit 1
fi
if ! command -v curl &>/dev/null; then
    echo "ERROR: curl is required." >&2
    exit 1
fi
if ! command -v kubectl &>/dev/null; then
    echo "ERROR: kubectl is required." >&2
    exit 1
fi
if ! command -v helm &>/dev/null; then
    echo "ERROR: helm is required." >&2
    exit 1
fi

RAPP_MANAGER_IP=$(kubectl --request-timeout=10s -n nonrtric get service rappmanager -o jsonpath='{.spec.clusterIP}')
if [ -z "$RAPP_MANAGER_IP" ] || [ "$RAPP_MANAGER_IP" = None ]; then
    echo "ERROR: rApp Manager service has no cluster IP." >&2
    exit 1
fi
BASE_URL="http://$RAPP_MANAGER_IP:8080/rapps"

request() {
    local EXPECTED=$1 METHOD=$2 URL=$3 RESPONSE CODE LIMIT=150
    shift 3
    if [ "$METHOD" = GET ]; then
        LIMIT=12
    fi
    RESPONSE=$(curl -sS --max-time "$LIMIT" -X "$METHOD" -w '\n%{http_code}' "$@" "$URL") || return 1
    CODE=${RESPONSE##*$'\n'}
    if [ "$CODE" != "$EXPECTED" ]; then
        printf 'ERROR: %s %s: HTTP %s\n%s\n' "$METHOD" "$URL" "$CODE" "${RESPONSE%$'\n'*}" >&2
        return 1
    fi
    case "$METHOD:$EXPECTED" in
    GET:* | POST:200) printf '%s' "${RESPONSE%$'\n'*}" ;;
    esac
}

acm_request() {
    local ACM_IP
    ACM_IP=$(kubectl --request-timeout=10s -n onap get service policy-clamp-runtime-acm -o jsonpath='{.spec.clusterIP}') || return 1
    # Pass the existing credentials without printing them
    kubectl --request-timeout=10s -n nonrtric get secret rappmanager-acm-secret -o json |
        jq -er '.data | "user = " + (((.username | @base64d) + ":" + (.password | @base64d)) | @json)' |
        request "$1" GET "http://$ACM_IP:6969/onap/policy/clamp/acm/v2/compositions/$2" --config -
}

# rApp Manager can report PRIMED before ACM
wait_for_acm_prime() {
    local COMPOSITION=$1 DEADLINE=$((SECONDS + 180)) REPLY STATE
    if [ -z "$COMPOSITION" ]; then
        echo "ERROR: rApp has no ACM composition." >&2
        return 1
    fi
    while ((SECONDS < DEADLINE)); do
        REPLY=$(acm_request 200 "$COMPOSITION") || return 1
        STATE=$(jq -er '[.state, .stateChangeResult] | join("/")' <<<"$REPLY") || return 1
        case "$STATE" in
        PRIMED/NO_ERROR) return 0 ;;
        */FAILED | */TIMEOUT) break ;;
        esac
        sleep 2
    done
    echo "ERROR: ACM composition $COMPOSITION did not finish priming (${STATE:-unknown})." >&2
    return 1
}

wait_for_acm_removal() {
    local ITEM=$1 DEADLINE=$((SECONDS + 45))
    while ((SECONDS < DEADLINE)); do
        if acm_request 404 "$ITEM" >/dev/null 2>&1; then
            return 0
        fi
        sleep 2
    done
    echo "ERROR: ACM removal not confirmed for $ITEM. Check status before retrying." >&2
    return 1
}

wait_for_state() {
    local URL=$1 EXPECTED=$2 TRANSITION=$3 DEADLINE=$((SECONDS + 120))
    local REPLY STATE REASON ACM_ID ACM_STATE
    while ((SECONDS < DEADLINE)); do
        REPLY=$(request 200 GET "$URL") || return 1
        STATE=$(jq -er '.state | strings' <<<"$REPLY") || return 1
        if [ "$STATE" = "$EXPECTED" ]; then
            printf '%s' "$REPLY"
            return 0
        fi
        REASON=$(jq -r '.reason // empty' <<<"$REPLY")
        if [ "$STATE" != "$TRANSITION" ] || [ -n "$REASON" ]; then
            echo "ERROR: Expected $EXPECTED at $URL; got $STATE. $REASON" >&2
            return 1
        fi
        ACM_ID=$(jq -r '.acm.acmInstanceId // empty' <<<"$REPLY")
        if [ -n "$4" ] && [ -n "$ACM_ID" ] && ACM_STATE=$(acm_request 200 "$4/instances/$ACM_ID" 2>/dev/null); then
            case "$(jq -r '.stateChangeResult' <<<"$ACM_STATE")" in
            FAILED | TIMEOUT)
                jq -r '"ERROR: ACM \(.deployState)/\(.stateChangeResult): \([.elements[]?.message // empty] | join("; "))"' <<<"$ACM_STATE" >&2
                return 1
                ;;
            esac
        fi
        sleep 2
    done
    echo "ERROR: Timed out waiting for $URL to reach $EXPECTED. Check status before retrying." >&2
    return 1
}

release_status() {
    local NAMESPACE=$1 RELEASE=$2 REQUIRE_READY=$3 RESOURCES
    RESOURCES=$(timeout 20 helm -n "$NAMESPACE" status "$RELEASE" --show-resources -o json |
        jq -ce '
        def ready:
            if .kind == "Pod" then
                .status.phase == "Succeeded" or (any(.status.conditions[]?; .type == "Ready" and .status == "True") and .metadata.deletionTimestamp == null)
            elif .kind == "Job" then any(.status.conditions[]?; .type == "Complete" and .status == "True")
            elif .kind == "DaemonSet" then
                .status.desiredNumberScheduled > 0 and .status.numberReady == .status.desiredNumberScheduled
            else
                (.spec.replicas // 1) > 0 and .status.readyReplicas == (.spec.replicas // 1)
            end;
        {status:.info.status, workloads:[.info.resources[]?[] |
            if .kind == "PodList" then .items[] else . end |
            select(.kind | IN("Deployment", "StatefulSet", "DaemonSet", "Job", "Pod")) |
            {name:(.kind + "/" + .metadata.name), ready:ready}],
         hello:[.info.resources[]?[] | select(.kind == "Service" and .metadata.name == "hello-world-chart-service") |
            "http://\(.spec.clusterIP):\(.spec.ports[0].port)/helloworld/v1"]}') || return 1
    jq -r '"  Helm status: \(.status)", (.workloads[] | "  \(.name): \(if .ready then "Ready" else "Not Ready" end)")' <<<"$RESOURCES"
    if jq -e '.workloads | length == 0' <<<"$RESOURCES" >/dev/null; then
        echo "  No workloads found"
    fi
    jq -r --arg ns "$NAMESPACE" '
        (.workloads[] | select(.name|startswith("Pod/")) | "  Logs: kubectl -n \($ns) logs \(.name | sub("^Pod/"; "pod/"))"),
        (.hello[] | "  HTTP: curl -fsS \(.)")' <<<"$RESOURCES"
    if [ "$REQUIRE_READY" = true ]; then
        jq -e '.status == "deployed" and (.workloads | length > 0 and all(.[]; .ready))' <<<"$RESOURCES" >/dev/null
    fi
}

show_instance() {
    local COMPOSITION=$1 INSTANCE=$2 REQUIRE_READY=$3 ACM_ID ACM_STATE CHARTS NAMESPACE RELEASE
    jq -r '"  Instance \(.rappInstanceId): \(.state)\(if .reason then " (\(.reason))" else "" end)"' <<<"$INSTANCE"
    ACM_ID=$(jq -r '.acm.acmInstanceId // empty' <<<"$INSTANCE")
    if [ -z "$COMPOSITION" ] || [ -z "$ACM_ID" ]; then
        [ "$REQUIRE_READY" = false ]
        return
    fi
    if ! ACM_STATE=$(acm_request 200 "$COMPOSITION/instances/$ACM_ID"); then
        echo "  ACM details unavailable"
        [ "$REQUIRE_READY" = false ]
        return
    fi
    jq -r '"  ACM: \(.deployState) / \(.stateChangeResult // "no result")"' <<<"$ACM_STATE"
    CHARTS=$(jq -r '.elements[]?.properties.chart | select(.namespace and .releaseName) | [.namespace,.releaseName] | @tsv' <<<"$ACM_STATE")
    if ! jq -e '.deployState == "DEPLOYED" and .stateChangeResult == "NO_ERROR"' <<<"$ACM_STATE" >/dev/null; then
        jq -r '.elements[]?.message // empty | "  \(.)"' <<<"$ACM_STATE"
        [ "$REQUIRE_READY" = false ] || return 1
        [ -n "$CHARTS" ] || return 0
        echo "  Helm references below do not establish instance ownership"
    fi
    if [ -z "$CHARTS" ]; then
        echo "  No Helm workload reported by ACM"
        [ "$REQUIRE_READY" = false ]
        return
    fi
    while IFS=$'\t' read -r NAMESPACE RELEASE; do
        echo "  Helm release: $NAMESPACE/$RELEASE"
        if ! release_status "$NAMESPACE" "$RELEASE" "$REQUIRE_READY" 2>/dev/null; then
            echo "  Workload missing or not Ready" >&2
            [ "$REQUIRE_READY" = false ] || return 1
        fi
    done <<<"$CHARTS"
}

helm_release_names() {
    timeout 20 helm -n "$1" list -a -o json | jq -er 'map(.name) | join("\n")'
}

show_sample() {
    case "$(basename "$1")" in
    rapp-hello-world.csar)
        echo 'Hello World rApp: HTTP server returning "Hello from /helloworld/v1"'
        ;;
    rapp-sample-ics-producer.csar)
        echo "Sample ICS Producer rApp: Send records to Kafka"
        ;;
    rapp-sample-ics-consumer.csar)
        echo "Sample ICS Consumer rApp: Receive records from Kafka"
        ;;
    rapp-hello-world-sme-invoker.csar)
        echo "Hello World SME Invoker rApp: Not validated, requires CAPIF configuration; for Helm only, supply a custom k8s-instance payload"
        ;;
    rapp-simple-ics-producer.csar)
        echo "Simple ICS Producer rApp: Not validated, Helm only by default; full operation requires compatible Kafka and the ACM HTTP participant"
        ;;
    rapp-simple-ics-consumer.csar)
        echo "Simple ICS Consumer rApp: Not validated, Helm only by default; full operation requires compatible Kafka and the ACM HTTP participant"
        ;;
    rapp-kserve.csar)
        echo "KServe rApp: Not validated, requires the KServe InferenceService API and has no Helm template"
        ;;
    rapp-all.csar)
        echo "Combined rApp: Not validated, requires KServe and A1 Policy Management configuration; for Helm only, supply a custom k8s-instance payload"
        ;;
    *)
        printf '%s: Not validated\n' "$(basename "$1")"
        ;;
    esac
}

# List packages and report existing instance status
if [ "$1" = --status ]; then
    if [ -z "$2" ]; then
        echo "Available packages:"
        for FILE in "$PARENT_DIR"/rApps/*.csar; do
            if [ -f "$FILE" ]; then
                show_sample "$FILE"
            fi
        done
    fi
    RAPPS=$(request 200 GET "$BASE_URL")
    RAPPS=$(jq -ce --arg id "$2" 'map(select($id == "" or .name == $id))' <<<"$RAPPS")
    if [ "$(jq length <<<"$RAPPS")" -eq 0 ]; then
        if [ -n "$2" ]; then
            echo "ERROR: rApp $2 not found." >&2
            exit 1
        fi
        echo "No rApps commissioned."
    fi
    while read -r RAPP; do
        jq -r '"\(.name): \(.state) [\(.packageName)]\(if .reason then " (\(.reason))" else "" end)"' <<<"$RAPP"
        COMPOSITION=$(jq -r '.compositionId // empty' <<<"$RAPP")
        while read -r INSTANCE; do
            show_instance "$COMPOSITION" "$INSTANCE" false
        done < <(jq -c '.rappInstances[]?' <<<"$RAPP")
    done < <(jq -c '.[]' <<<"$RAPPS")
    exit 0
fi

WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT

stored_package() {
    local LOCATION NAME
    LOCATION=$(jq -er '.packageLocation | strings | select(startswith("/"))' <<<"$1")
    NAME=$(jq -er '.packageName | strings | select(test("^[A-Za-z0-9][A-Za-z0-9._-]*[.]csar$"))' <<<"$1")
    timeout 20 kubectl -n nonrtric exec sts/rappmanager -c container-rappmanager -- cat -- "$LOCATION/$RAPP_ID/$NAME" >"$WORK_DIR/commissioned.csar"
}

# Check for conflicting use of Sample ICS information type
check_sample_ics() {
    if [[ "$RAPP_ID" != rapp-sample-ics-producer && "$RAPP_ID" != rapp-sample-ics-consumer ]]; then
        return 0
    fi
    local ARCHIVE=$1 ICS_IP ICS_URL PRODUCERS CODE TYPE_SCHEMA
    ICS_IP=$(kubectl --request-timeout=10s -n nonrtric get service informationservice -o jsonpath='{.spec.clusterIP}')
    ICS_URL="http://$ICS_IP:9082"
    PRODUCERS=$(request 200 GET "$ICS_URL/data-producer/v1/info-producers?infoTypeId=type1")
    if ! request 200 GET "$ICS_URL/data-consumer/v1/info-jobs?infoTypeId=type1" | jq -e '. == []' >/dev/null; then
        echo "ERROR: ICS type1 already has a subscription or could not be checked." >&2
        return 1
    fi
    if [ "$RAPP_ID" = rapp-sample-ics-consumer ] && ! kubectl --request-timeout=10s -n onap get deployment kafka-producer -o json 2>/dev/null |
        jq -e '.status.readyReplicas > 0 and .metadata.annotations["meta.helm.sh/release-name"] == "ics-producer"' >/dev/null; then
        echo "ERROR: Deploy the Sample ICS Producer before the consumer." >&2
        return 1
    fi
    if [ "$RAPP_ID" = rapp-sample-ics-consumer ]; then
        if jq -e '. == ["ics-sample-producer"]' <<<"$PRODUCERS" >/dev/null; then
            return 0
        fi
        echo "ERROR: ICS type1 must have only the Sample ICS Producer registered." >&2
        return 1
    fi
    if ! jq -e '. == []' <<<"$PRODUCERS" >/dev/null; then
        echo "ERROR: ICS type1 already has a producer." >&2
        return 1
    fi
    CODE=$(curl -sS --max-time 10 -o "$WORK_DIR/info-type.json" -w '%{http_code}' "$ICS_URL/data-producer/v1/info-types/type1")
    case "$CODE" in
    200)
        TYPE_SCHEMA=$(unzip -p "$ARCHIVE" Files/Dme/producerinfotypes/type1.json | jq -ceS '.info_job_data_schema')
        if [ "$TYPE_SCHEMA" != "$(jq -ceS '.info_job_data_schema' "$WORK_DIR/info-type.json")" ]; then
            echo "ERROR: ICS already has a different type1 definition. No deployment was made." >&2
            return 1
        fi
        ;;
    404) ;;
    *)
        echo "ERROR: Could not check the ICS information type (HTTP $CODE)." >&2
        return 1
        ;;
    esac
}

# Check repository access and conflicting Helm releases
check_charts() {
    local ARCHIVE=$1 TEMPLATE=$2 UPLOADED=$3 CHARTS HELM_CONFIG NAMESPACE RELEASE REPOSITORY NAME VERSION CODE HASH RELEASES
    if [[ ! "$TEMPLATE" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
        echo "ERROR: Invalid ACM template name." >&2
        return 1
    fi
    local TEMPLATE_JSON
    TEMPLATE_JSON=$(unzip -p "$ARCHIVE" "Files/Acm/instances/$TEMPLATE.json") || {
        echo "ERROR: Instance template $TEMPLATE was not found in the CSAR." >&2
        return 1
    }
    if jq -e 'any(.elements[]?; .properties.kserveInferenceEntities != null)' <<<"$TEMPLATE_JSON" >/dev/null &&
        ! kubectl --request-timeout=10s get crd inferenceservices.serving.kserve.io -o name >/dev/null 2>&1; then
        echo "ERROR: Template $TEMPLATE requires the KServe InferenceService API." >&2
        return 1
    fi
    CHARTS=$(jq -er '.elements[]?.properties.chart | select(.namespace and .releaseName and .repository.address and .chartId.name and .chartId.version) |
            [.namespace,.releaseName,.repository.address,.chartId.name,.chartId.version] | @tsv' <<<"$TEMPLATE_JSON") || {
        echo "ERROR: No chart with a repository found in ACM template $TEMPLATE." >&2
        echo "This launcher checks readiness through Helm. Use a Helm-backed instance template or the sample's own deployment procedure." >&2
        return 1
    }
    HELM_CONFIG=$(kubectl --request-timeout=10s -n onap get configmap onap-policy-clamp-ac-k8s-ppnt-configmap -o json |
        jq -er '.data["KubernetesParticipantParameters.yaml"]' | yq -o=json '.helm' -)
    while IFS=$'\t' read -r NAMESPACE RELEASE REPOSITORY NAME VERSION; do
        if ! jq -e --arg url "$REPOSITORY" '
            any(.repos[]?; .address == $url) and (.protocols | index($url | split(":")[0]) != null)
        ' <<<"$HELM_CONFIG" >/dev/null; then
            echo "ERROR: Chart repository is not permitted: $REPOSITORY" >&2
            return 1
        fi
        curl -fsS --max-time 12 -o /dev/null "${REPOSITORY%/}/index.yaml" || return 1
        RELEASES=$(helm_release_names "$NAMESPACE")
        if grep -Fxq -- "$RELEASE" <<<"$RELEASES"; then
            echo "ERROR: Helm release $NAMESPACE/$RELEASE already exists." >&2
            return 1
        fi
        CODE=$(curl -sS --max-time 15 -o "$WORK_DIR/chart.tgz" -w '%{http_code}' "${REPOSITORY%/}/charts/$NAME-$VERSION.tgz")
        if [ "$CODE" = 200 ]; then
            HASH=$(unzip -p "$ARCHIVE" "Artifacts/Deployment/HELM/$NAME-$VERSION.tgz" | sha256sum)
            if [ "${HASH%% *}" != "$(sha256sum "$WORK_DIR/chart.tgz" | cut -d' ' -f1)" ]; then
                echo "ERROR: Chart $NAME-$VERSION in ChartMuseum differs from package." >&2
                return 1
            fi
        elif [ "$CODE" != 404 ] || [ "$UPLOADED" = true ]; then
            echo "ERROR: Chart $NAME-$VERSION is unavailable (HTTP $CODE)." >&2
            return 1
        fi
    done <<<"$CHARTS"
}

# Deploy instance and verify the Kubernetes workload
deploy_instance() {
    local REPORT DEADLINE
    echo "Deploying $RAPP_ID ($INSTANCE_ID)..."
    wait_for_acm_prime "$COMPOSITION"
    request 202 PUT "$INSTANCE_URL" -H 'Content-Type: application/json' -d '{"deployOrder":"DEPLOY"}'
    INSTANCE=$(wait_for_state "$INSTANCE_URL" DEPLOYED DEPLOYING "$COMPOSITION")
    DEADLINE=$((SECONDS + 60))
    while ((SECONDS < DEADLINE)); do
        if REPORT=$(show_instance "$COMPOSITION" "$INSTANCE" true 2>&1); then
            printf '%s\n' "$REPORT"
            echo "Deployed $RAPP_ID, instance $INSTANCE_ID."
            return 0
        fi
        sleep 2
    done
    printf '%s\n' "$REPORT" >&2
    echo "ERROR: $RAPP_ID reached DEPLOYED, but its workload did not become Ready." >&2
    return 1
}

# Manage an existing instance or remove a package
if [[ "$1" = --remove || "$1" = --undeploy || "$1" = --deploy ]]; then
    RAPP_ID="$2"
    RAPP_URL="$BASE_URL/$RAPP_ID"
    INSTANCE_ID="$3"
    RAPP=$(request 200 GET "$RAPP_URL")
    COMPOSITION=$(jq -r '.compositionId // empty' <<<"$RAPP")
    if [ -n "$INSTANCE_ID" ]; then
        INSTANCE_URL="$RAPP_URL/instance/$INSTANCE_ID"
        INSTANCE=$(request 200 GET "$INSTANCE_URL")
        STATE=$(jq -er '.state' <<<"$INSTANCE")
        ACM_ID=$(jq -r '.acm.acmInstanceId // empty' <<<"$INSTANCE")
        if [ "$1" = --deploy ]; then
            if [ "$STATE" != UNDEPLOYED ] || [ -n "$ACM_ID" ]; then
                echo "ERROR: Instance $INSTANCE_ID is not ready to deploy. Check --status." >&2
                exit 1
            fi
            stored_package "$RAPP"
            check_sample_ics "$WORK_DIR/commissioned.csar"
            check_charts "$WORK_DIR/commissioned.csar" "$(jq -er '.acm.instance' <<<"$INSTANCE")" true
            deploy_instance
            exit 0
        fi
        CHARTS=""
        if [ "$STATE" = DEPLOYED ] && [ -n "$COMPOSITION" ] && [ -n "$ACM_ID" ]; then
            DETAILS=$(acm_request 200 "$COMPOSITION/instances/$ACM_ID")
            CHARTS=$(jq -r '.elements[]?.properties.chart | select(.namespace and .releaseName) | [.namespace,.releaseName] | @tsv' <<<"$DETAILS")
        fi
        case "$STATE" in
        DEPLOYED)
            request 202 PUT "$INSTANCE_URL" -H 'Content-Type: application/json' -d '{"deployOrder":"UNDEPLOY"}'
            wait_for_state "$INSTANCE_URL" UNDEPLOYED UNDEPLOYING "$COMPOSITION" >/dev/null
            ;;
        UNDEPLOYING) wait_for_state "$INSTANCE_URL" UNDEPLOYED UNDEPLOYING "$COMPOSITION" >/dev/null ;;
        UNDEPLOYED) ;;
        *)
            echo "ERROR: Cannot undeploy instance $INSTANCE_ID in state $STATE. Check --status." >&2
            exit 1
            ;;
        esac
        if [ -n "$COMPOSITION" ] && [ -n "$ACM_ID" ]; then
            wait_for_acm_removal "$COMPOSITION/instances/$ACM_ID"
        fi
        if [ -n "$CHARTS" ]; then
            while IFS=$'\t' read -r NAMESPACE RELEASE; do
                RELEASES=$(helm_release_names "$NAMESPACE")
                if grep -Fxq -- "$RELEASE" <<<"$RELEASES"; then
                    echo "ERROR: Helm release $NAMESPACE/$RELEASE still exists." >&2
                    exit 1
                fi
            done <<<"$CHARTS"
        fi
        if [ "$1" = --remove ]; then
            request 204 DELETE "$INSTANCE_URL"
            echo "Removed instance $INSTANCE_ID from $RAPP_ID."
        else
            echo "Undeployed $RAPP_ID, instance $INSTANCE_ID."
        fi
    elif [ "$1" = --remove ]; then
        if ! jq -e '(.rappInstances // {}) | length == 0' <<<"$RAPP" >/dev/null; then
            echo "ERROR: $2 still has instances. Select an instance to remove first." >&2
            exit 1
        fi
        case "$(jq -er '.state' <<<"$RAPP")" in
        PRIMED)
            wait_for_acm_prime "$COMPOSITION"
            request 200 PUT "$RAPP_URL" -H 'Content-Type: application/json' -d '{"primeOrder":"DEPRIME"}'
            wait_for_state "$RAPP_URL" COMMISSIONED DEPRIMING >/dev/null
            ;;
        DEPRIMING) wait_for_state "$RAPP_URL" COMMISSIONED DEPRIMING >/dev/null ;;
        COMMISSIONED) ;;
        *)
            echo "ERROR: $2 is not ready for removal. Check --status." >&2
            exit 1
            ;;
        esac
        if [ -n "$COMPOSITION" ]; then
            wait_for_acm_removal "$COMPOSITION"
        fi
        request 200 DELETE "$RAPP_URL"
        echo "Removed $2. Charts in ChartMuseum are retained."
    fi
    exit 0
fi

RAPP_FILE="$1"
PAYLOAD_FILE="$2"
if [ -f "$RAPP_FILE" ]; then
    RAPP_FILE=$(realpath "$RAPP_FILE")
fi
if [ -f "$PAYLOAD_FILE" ]; then
    PAYLOAD_FILE=$(realpath "$PAYLOAD_FILE")
fi
cd "$PARENT_DIR"

# Interactive rApp selection
if [ -z "$RAPP_FILE" ]; then
    shopt -s nullglob
    CSAR_FILES=(rApps/*.csar)
    if [ "${#CSAR_FILES[@]}" -eq 0 ]; then
        echo "ERROR: No CSARs in rApps/. Run install_scripts/generate_sample_rapps.sh." >&2
        exit 1
    fi
    echo "Available rApps:"
    for INDEX in "${!CSAR_FILES[@]}"; do
        echo "    $((INDEX + 1)). $(show_sample "${CSAR_FILES[$INDEX]}")"
    done
    while read -r -p "Select rApp (number): " SELECTION; do
        if [[ "$SELECTION" =~ ^[0-9]+$ ]] && [ "$SELECTION" -ge 1 ] && [ "$SELECTION" -le "${#CSAR_FILES[@]}" ]; then
            RAPP_FILE="${CSAR_FILES[$((10#$SELECTION - 1))]}"
            break
        fi
        echo "Invalid selection."
    done
fi
if [ ! -f "$RAPP_FILE" ] || [[ "$RAPP_FILE" != *.csar ]]; then
    echo "ERROR: CSAR not found: $RAPP_FILE" >&2
    exit 1
fi
if ! command -v unzip &>/dev/null; then
    echo "ERROR: unzip is required." >&2
    exit 1
fi
if ! command -v yq &>/dev/null; then
    echo "ERROR: yq is required." >&2
    exit 1
fi

RAPP_ID=$(basename "$RAPP_FILE" .csar)
if [[ ! "$RAPP_ID" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
    echo "ERROR: Invalid rApp name: $RAPP_ID" >&2
    exit 1
fi
DESCRIPTOR=$(unzip -p "$RAPP_FILE" Definitions/asd.yaml |
    yq -o=json '.topology_template.node_templates.applicationServiceDescriptor.properties | .descriptor_version |= to_string' - |
    jq -ce 'select(.descriptor_id and .descriptor_invariant_id and .descriptor_version)')
APPLICATION=$(jq -er '.application_name' <<<"$DESCRIPTOR")

case "$RAPP_ID:$APPLICATION" in
rapp-hello-world:rapp-hello-world | rapp-sample-ics-producer:rapp-ics-producer | rapp-sample-ics-consumer:rapp-ics-consumer) ;;
*)
    DESCRIPTION=$(show_sample "$RAPP_FILE")
    if [[ "$DESCRIPTION" == *": Not validated, "* ]]; then
        printf 'WARNING: %s\n' "$DESCRIPTION" >&2
    else
        echo "WARNING: $RAPP_ID is not validated. Additional configuration or dependencies may be required." >&2
    fi
    if [ -z "$1" ] && [ -t 0 ]; then
        read -r -p "Continue? [y/N] " CONFIRM || exit 0
        [[ "$CONFIRM" = [yY] || "${CONFIRM,,}" = yes ]] || exit 0
    fi
    ;;
esac

INSTANCE_ID=$(cat /proc/sys/kernel/random/uuid)
if [ -n "$PAYLOAD_FILE" ]; then
    PAYLOAD=$(jq -ce --arg id "$INSTANCE_ID" '.rappInstanceId //= $id' "$PAYLOAD_FILE")
elif [ "$APPLICATION" = rapp-hello-world ]; then
    # The sample SME descriptor lacks the security method required by CAPIF
    PAYLOAD=$(jq -nc --arg id "$INSTANCE_ID" '{rappInstanceId: $id, acm: {instance: "k8s-instance"}}')
elif [[ "$RAPP_ID:$APPLICATION" = rapp-sample-ics-producer:rapp-ics-producer || "$RAPP_ID:$APPLICATION" = rapp-sample-ics-consumer:rapp-ics-consumer ]]; then
    ROLE=${RAPP_ID##*-}
    if ! unzip -p "$RAPP_FILE" "Artifacts/Deployment/HELM/ics-$ROLE-0.1.1.tgz" >/dev/null 2>&1; then
        echo "ERROR: Regenerate the Sample ICS package with ./install_scripts/generate_sample_rapps.sh." >&2
        exit 1
    fi
    if [ "$ROLE" = producer ]; then
        PAYLOAD=$(jq -nc --arg id "$INSTANCE_ID" '{rappInstanceId:$id, acm:{instance:"k8s-instance"}, dme:{infoProducer:"ics-sample-producer", infoTypesProducer:["type1"]}}')
    else
        PAYLOAD=$(jq -nc --arg id "$INSTANCE_ID" '{rappInstanceId:$id, acm:{instance:"k8s-instance"}, dme:{infoConsumer:"ics-sample-consumer"}}')
    fi
else
    # Select an ACM template from the sample
    TEMPLATES=$(unzip -Z1 "$RAPP_FILE" | sed -nE 's@^Files/Acm/instances/([A-Za-z0-9][A-Za-z0-9._-]*)\.json$@\1@p')
    if [ "$APPLICATION" = rapp-all ] && grep -Fxq all-instance <<<"$TEMPLATES"; then
        TEMPLATE=all-instance
    elif [[ "$RAPP_ID:$APPLICATION" = rapp-simple-ics-producer:rapp-ics-producer || "$RAPP_ID:$APPLICATION" = rapp-simple-ics-consumer:rapp-ics-consumer ]]; then
        if ! grep -Fxq workload-instance <<<"$TEMPLATES"; then
            echo "ERROR: Regenerate the Simple ICS package with ./install_scripts/generate_sample_rapps.sh." >&2
            exit 1
        fi
        TEMPLATE=workload-instance
        echo "Deploying only the Helm workload. HTTP actions and DME registration are not enabled."
    elif [ -n "$TEMPLATES" ] && [[ "$TEMPLATES" != *$'\n'* ]]; then
        TEMPLATE="$TEMPLATES"
    else
        echo "ERROR: No single ACM instance template can be selected. Supply a JSON payload with acm.instance set to a template in the CSAR." >&2
        if [ -n "$TEMPLATES" ]; then
            printf 'Available templates:\n%s\n' "$TEMPLATES" >&2
        fi
        exit 1
    fi
    PAYLOAD=$(jq -nc --arg id "$INSTANCE_ID" --arg template "$TEMPLATE" '{rappInstanceId:$id, acm:{instance:$template}}')
    if [ "$APPLICATION" = rapp-hello-world-sme-invoker ]; then
        if ! INVOKER=$(unzip -p "$RAPP_FILE" Files/Sme/invokers/invoker-app1.json); then
            echo "ERROR: The SME sample requires its invoker configuration. Supply the upstream package or an appropriate JSON payload." >&2
            exit 1
        fi
        if jq -e 'any(.[]; .notificationDestination == "http://NOT_USED_HERE")' <<<"$INVOKER" >/dev/null; then
            echo "ERROR: The SME sample contains placeholder CAPIF enrollment settings. Configure the invoker or supply a k8s-instance payload for Helm only." >&2
            exit 1
        fi
        PAYLOAD=$(jq -c '.sme = {invokers:"invoker-app1"}' <<<"$PAYLOAD")
    fi
fi
INSTANCE_ID=$(jq -er '.rappInstanceId | strings' <<<"$PAYLOAD")
TEMPLATE=$(jq -er '.acm.instance | strings' <<<"$PAYLOAD")
if [[ ! "$INSTANCE_ID" =~ $UUID_PATTERN ]]; then
    echo "ERROR: Invalid instance UUID." >&2
    exit 1
fi
RAPP_URL="$BASE_URL/$RAPP_ID"
RAPPS=$(request 200 GET "$BASE_URL")

# Reuse an identical commissioned package
EXISTING=$(jq -ce --arg id "$RAPP_ID" --argjson asd "$DESCRIPTOR" '
    map(select(.name == $id or .asdMetadata.descriptor_id == $asd.descriptor_id or
        .asdMetadata.descriptor_invariant_id == $asd.descriptor_invariant_id))' <<<"$RAPPS")
if [ "$(jq length <<<"$EXISTING")" -gt 0 ]; then
    if ! jq -e --arg id "$RAPP_ID" --argjson asd "$DESCRIPTOR" '
        length == 1 and (.[0] | .name == $id and .asdMetadata.descriptor_id == $asd.descriptor_id and
        .asdMetadata.descriptor_invariant_id == $asd.descriptor_invariant_id and
        .asdMetadata.descriptor_version == $asd.descriptor_version)' <<<"$EXISTING" >/dev/null; then
        echo "ERROR: rApp name or descriptor already in use by $(jq -r 'map(.name) | join(", ")' <<<"$EXISTING"). No changes made." >&2
        exit 1
    fi
    RAPP=$(jq -c '.[0]' <<<"$EXISTING")
    if jq -e --arg id "$INSTANCE_ID" 'any(.rappInstances[]?; .rappInstanceId == $id)' <<<"$RAPP" >/dev/null; then
        echo "ERROR: Instance ID $INSTANCE_ID is already in use by $RAPP_ID." >&2
        printf 'To inspect it, run: %q --status %q\n' "$SCRIPT_DIR/install_rapp.sh" "$RAPP_ID" >&2
        exit 1
    fi
    if ! command -v python3 &>/dev/null; then
        echo "ERROR: Python 3 is required to compare packages." >&2
        exit 1
    fi
    stored_package "$RAPP"
    # Compare package files without ZIP timestamps
    if ! python3 - "$RAPP_FILE" "$WORK_DIR/commissioned.csar" <<'PY'; then
from hashlib import sha256
from sys import argv
from zipfile import ZipFile

def files(path):
    with ZipFile(path) as package:
        return sorted((entry.filename, sha256(package.read(entry)).digest())
                      for entry in package.infolist() if not entry.is_dir())

raise SystemExit(files(argv[1]) != files(argv[2]))
PY

        echo "ERROR: $RAPP_ID is already commissioned with a different CSAR." >&2
        echo "Remove its instances first, then remove package:" >&2
        printf '  %q --remove %q\n' "$SCRIPT_DIR/install_rapp.sh" "$RAPP_ID" >&2
        exit 1
    fi
    RAPP_FILE="$WORK_DIR/commissioned.csar"

    # Each template uses fixed workload names
    ACTIVE=$(jq -c --arg template "$TEMPLATE" '
        first(.rappInstances[]? | select(.acm.instance == $template and
            (.state != "UNDEPLOYED" or .acm.acmInstanceId != null))) // empty' <<<"$RAPP")
    if [ -n "$ACTIVE" ]; then
        ACTIVE_ID=$(jq -er '.rappInstanceId' <<<"$ACTIVE")
        ACTIVE_STATE=$(jq -er '.state' <<<"$ACTIVE")
        if [ -z "$PAYLOAD_FILE" ] && [ "$ACTIVE_STATE" = DEPLOYED ]; then
            echo "$RAPP_ID is already deployed."
            show_instance "$(jq -r '.compositionId // empty' <<<"$RAPP")" "$ACTIVE" true
            exit 0
        fi
        echo "ERROR: Instance $ACTIVE_ID is $ACTIVE_STATE and uses the same workload names." >&2
        printf 'To inspect it, run: %q --status %q\n' "$SCRIPT_DIR/install_rapp.sh" "$RAPP_ID" >&2
        if [ "$ACTIVE_STATE" = DEPLOYED ]; then
            printf 'To undeploy it, run: %q --undeploy %q %q\n' "$SCRIPT_DIR/install_rapp.sh" "$RAPP_ID" "$ACTIVE_ID" >&2
        fi
        exit 1
    fi
fi
check_sample_ics "$RAPP_FILE"
check_charts "$RAPP_FILE" "$TEMPLATE" false

# Commission and prime package before creating instance
if [ "$(jq length <<<"$EXISTING")" -eq 0 ]; then
    echo "Commissioning $RAPP_ID..."
    request 202 POST "$RAPP_URL" -F "file=@$RAPP_FILE"
    STATE=$(request 200 GET "$RAPP_URL" | jq -er '.state')
else
    echo "Reusing package $RAPP_ID."
    STATE=$(jq -er '.[0].state' <<<"$EXISTING")
fi
case "$STATE" in
COMMISSIONED)
    echo "Priming $RAPP_ID..."
    request 200 PUT "$RAPP_URL" -H 'Content-Type: application/json' -d '{"primeOrder":"PRIME"}'
    RAPP=$(wait_for_state "$RAPP_URL" PRIMED PRIMING)
    ;;
PRIMED) RAPP=$(request 200 GET "$RAPP_URL") ;;
*)
    echo "ERROR: Cannot install while $RAPP_ID is $STATE." >&2
    exit 1
    ;;
esac
COMPOSITION=$(jq -er '.compositionId | strings' <<<"$RAPP")
check_charts "$RAPP_FILE" "$TEMPLATE" true

echo "Creating instance for $RAPP_ID..."
INSTANCE_ID=$(request 200 POST "$RAPP_URL/instance" -H 'Content-Type: application/json' -d "$PAYLOAD" | jq -er '.rappInstanceId | strings')
INSTANCE_URL="$RAPP_URL/instance/$INSTANCE_ID"
wait_for_state "$INSTANCE_URL" UNDEPLOYED UNDEPLOYED >/dev/null

deploy_instance

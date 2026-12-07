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

from base64 import b64decode
from gzip import GzipFile
from io import BytesIO
from pathlib import Path
from shlex import join, quote
from subprocess import check_output
from time import monotonic, sleep
from uuid import NAMESPACE_URL, uuid4, uuid5
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo
import json
import sys
import tarfile

from kubernetes import client, config
import pytest
import requests
import yaml


TEST_NAME = "hello-world-lifecycle-test"
TEMPLATE = "Files/Acm/instances/k8s-instance.json"


def make_test_package(source, destination):
    # Create an isolated test package from the generated Hello World CSAR
    with ZipFile(source) as sample, ZipFile(destination, "w", ZIP_DEFLATED) as package:
        instance = json.loads(sample.read(TEMPLATE))
        element, = instance["elements"].values()
        chart = element["properties"]["chart"]
        original, version = chart["chartId"]["name"], chart["chartId"]["version"]
        artifact = f"Artifacts/Deployment/HELM/{original}-{version}.tgz"
        test_artifact = artifact.replace(original, TEST_NAME)
        original_name = original.encode()
        test_name = TEST_NAME.encode()
        # Rebuild Helm chart with test-specific names and fixed timestamp
        archive = BytesIO()
        with tarfile.open(fileobj=BytesIO(sample.read(artifact)), mode="r:gz") as upstream:
            with GzipFile(fileobj=archive, mode="wb", mtime=0) as compressed, tarfile.open(fileobj=compressed, mode="w") as test_chart:
                for entry in upstream:
                    assert entry.isfile(), f"Unexpected chart entry: {entry.name}"
                    data = upstream.extractfile(entry).read()
                    if entry.name.endswith(("/Chart.yaml", "/templates/deployment.yaml", "/templates/service.yaml")):
                        data = data.replace(original_name, test_name)
                    if entry.name.endswith("/templates/deployment.yaml"):
                        pod_spec = b"    spec:\n      containers:\n"
                        assert data.count(pod_spec) == 1, "Hello World chart pod template changed"
                        data = data.replace(pod_spec, b"    spec:\n      nodeSelector:\n        kubernetes.io/arch: amd64\n      containers:\n")
                    entry.name = entry.name.replace(original, TEST_NAME, 1)
                    entry.size = len(data)
                    test_chart.addfile(entry, BytesIO(data))
        # Keep chart names, ACM IDs, and descriptor IDs stable across test runs
        chart["chartId"]["name"] = chart["releaseName"] = chart["podName"] = TEST_NAME
        instance["name"] = TEST_NAME
        element["id"] = str(uuid5(NAMESPACE_URL, TEST_NAME + "/element"))
        instance["elements"] = {element["id"]: element}
        asd = yaml.safe_load(sample.read("Definitions/asd.yaml"))
        node = asd["topology_template"]["node_templates"]["applicationServiceDescriptor"]
        for key in ("descriptor_id", "descriptor_invariant_id"):
            node["properties"][key] = str(uuid5(NAMESPACE_URL, TEST_NAME + "/" + key))
        for item in node["artifacts"].values():
            if item["file"] == artifact:
                item["file"] = test_artifact
        # Update CSAR descriptor, instance template, and manifest
        changes = {
            TEMPLATE: json.dumps(instance),
            "Definitions/asd.yaml": yaml.safe_dump(asd),
            "asd.mf": sample.read("asd.mf").replace(artifact.encode(), test_artifact.encode()),
        }
        for name in sample.namelist():
            if name != artifact and not name.endswith("/"):
                package.writestr(ZipInfo(name), changes.get(name, sample.read(name)), ZIP_DEFLATED)
        package.writestr(ZipInfo(test_artifact), archive.getvalue(), ZIP_DEFLATED)
    return chart


def wait_for_state(session, url, expected, timeout=120, acm=None):
    deadline = monotonic() + timeout
    while monotonic() < deadline:
        response = session.get(url, timeout=10)
        response.raise_for_status()
        status = response.json()
        if status["state"] == expected:
            return status
        acm_id = (status.get("acm") or {}).get("acmInstanceId")
        if acm and acm_id:
            acm_instance(session, f"{acm[0]}/instances/{acm_id}", acm[1])
        assert not status.get("reason"), f"{url}: {status['reason']}"
        sleep(2)
    pytest.fail(f"{url} did not reach {expected}: {status['state']}")


def wait_for_workload(apps, core, namespace, release, ready, timeout=120):
    deadline = monotonic() + timeout
    while monotonic() < deadline:
        try:
            deployment = apps.read_namespaced_deployment_status(
                f"{release}-deployment", namespace, _request_timeout=10
            )
            if ready and deployment.status.ready_replicas == 1:
                assert deployment.metadata.annotations["meta.helm.sh/release-name"] == release
                service = core.read_namespaced_service(f"{release}-service", namespace, _request_timeout=10)
                assert service.metadata.annotations["meta.helm.sh/release-name"] == release
                return f"http://{service.spec.cluster_ip}:{service.spec.ports[0].port}"
        except client.exceptions.ApiException as error:
            if error.status != 404:
                raise
            if not ready:
                releases = json.loads(check_output(["helm", "-n", namespace, "list", "-a", "-o", "json"], timeout=15))
                pods = core.list_namespaced_pod(namespace, label_selector=f"app={release}-container", _request_timeout=10)
                try:
                    core.read_namespaced_service(f"{release}-service", namespace, _request_timeout=10)
                except client.exceptions.ApiException as service_error:
                    if service_error.status != 404:
                        raise
                    if not pods.items and all(item["name"] != release for item in releases):
                        return
        sleep(2)
    pytest.fail(f"Hello World deployment did not become {'Ready' if ready else 'absent'}")


def test_hello_world_lifecycle(tmp_path):
    print()
    print("Checking Kubernetes nodes for the Hello World rApp")
    config.load_kube_config()
    core = client.CoreV1Api()
    nodes = core.list_node(_request_timeout=10).items
    assert nodes, "No Kubernetes nodes found"
    if not any(node.status.node_info.architecture == "amd64" for node in nodes):
        pytest.skip("The official Hello World image requires an AMD64 node")

    sample = Path(__file__).resolve().parents[1] / "rApps" / "rapp-hello-world.csar"
    assert sample.is_file(), f"Generate the official sample CSAR first: {sample}"
    csar = tmp_path / f"{TEST_NAME}.csar"
    print(f"Creating test package from {sample}")
    chart = make_test_package(sample, csar)

    service = core.read_namespaced_service("rappmanager", "nonrtric", _request_timeout=10)
    acm = core.read_namespaced_service("policy-clamp-runtime-acm", "onap", _request_timeout=10)
    acm_url = f"http://{acm.spec.cluster_ip}:6969/onap/policy/clamp/acm/v2/compositions"
    secret = core.read_namespaced_secret("rappmanager-acm-secret", "nonrtric", _request_timeout=10)
    acm_auth = tuple(b64decode(secret.data[key]).decode() for key in ("username", "password"))
    apps = client.AppsV1Api()
    rapp_id = TEST_NAME
    base_url = f"http://{service.spec.cluster_ip}:8080/rapps"
    rapp_url = f"{base_url}/{rapp_id}"
    instance_id = str(uuid4())
    instance_url = f"{rapp_url}/instance/{instance_id}"

    repository = chart["repository"]["address"]
    name, version = chart["chartId"]["name"], chart["chartId"]["version"]
    namespace, release = chart["namespace"], chart["releaseName"]
    archive_url = f"{repository}/charts/{name}-{version}.tgz"
    with ZipFile(csar) as package:
        chart_bytes = package.read(f"Artifacts/Deployment/HELM/{name}-{version}.tgz")

    with requests.Session() as session:
        # Check for existing test resources before deployment
        print(f"rApp Manager: {base_url}")
        print(f"Checking for existing test resources: {rapp_id}, Helm release {release} in {namespace}")
        remove_sample(session, rapp_url, apps, core, chart, chart_bytes, acm_url, acm_auth)
        assert session.get(archive_url, timeout=10).status_code == 404, "Sample chart already exists"
        assert session.get(rapp_url, timeout=10).status_code == 404, "Test rApp already exists"
        wait_for_workload(apps, core, namespace, release, ready=False, timeout=5)

        original_error = None
        try:
            # Commission rApp package
            print(f"Commissioning rApp package: {csar}")
            print(f"    Console command: curl -X POST {quote(rapp_url)} -F {quote(f'file=@{csar}')}")
            print()
            with csar.open("rb") as package:
                response = session.post(rapp_url, files={"file": package}, timeout=30)
            assert response.status_code == 202, response.text
            print("Waiting for rApp state: COMMISSIONED")
            status = wait_for_state(session, rapp_url, "COMMISSIONED", 30)
            assert status["name"] == rapp_id and status["packageName"] == csar.name
            print(f"Checking rApp in list: {base_url}")
            response = session.get(base_url, timeout=10)
            response.raise_for_status()
            assert any(rapp["name"] == rapp_id for rapp in response.json())

            # Prime rApp package and wait for ACM
            print(f"Priming rApp: {rapp_id}")
            print(
                f"    Console command: curl -X PUT {quote(rapp_url)} "
                """-H 'Content-Type: application/json' -d '{"primeOrder": "PRIME"}'"""
            )
            print()
            session.put(rapp_url, json={"primeOrder": "PRIME"}, timeout=60).raise_for_status()
            print("Waiting for rApp state: PRIMED")
            composition_id = wait_for_state(session, rapp_url, "PRIMED").get("compositionId")
            assert composition_id, "Missing ACM composition ID"
            print(f"Waiting for ACM composition to be primed: {composition_id}")
            wait_for_acm_prime(session, f"{acm_url}/{composition_id}", acm_auth)
            print(f"Checking published chart: {archive_url}")
            assert session.get(archive_url, timeout=10).status_code == 200

            # Create and deploy rApp instance
            print(f"Creating rApp instance: {instance_id}")
            instance_payload = {"rappInstanceId": instance_id, "acm": {"instance": "k8s-instance"}}
            print(
                f"    Console command: curl -X POST {quote(f'{rapp_url}/instance')} "
                f"-H 'Content-Type: application/json' -d {quote(json.dumps(instance_payload))}"
            )
            print()
            response = session.post(f"{rapp_url}/instance", json=instance_payload, timeout=15)
            response.raise_for_status()
            assert response.json()["rappInstanceId"] == instance_id
            print("Waiting for instance state: UNDEPLOYED")
            wait_for_state(session, instance_url, "UNDEPLOYED", 30)
            print(f"Deploying rApp instance: {instance_id}")
            print(
                f"    Console command: curl -X PUT {quote(instance_url)} "
                """-H 'Content-Type: application/json' -d '{"deployOrder": "DEPLOY"}'"""
            )
            print()
            session.put(instance_url, json={"deployOrder": "DEPLOY"}, timeout=60).raise_for_status()
            print("Waiting for instance state: DEPLOYED")
            assert wait_for_state(session, instance_url, "DEPLOYED")["acm"].get("acmInstanceId"), "Missing ACM instance ID"

            # Verify workload readiness and HTTP response
            print(f"Waiting for Helm workload {release} in {namespace} to become ready")
            endpoint = wait_for_workload(apps, core, namespace, release, ready=True)
            print(f"Checking Hello World endpoint: {endpoint}/helloworld/v1")
            print(f"    Console command: curl -X GET {quote(f'{endpoint}/helloworld/v1')}")
            print()
            response = session.get(f"{endpoint}/helloworld/v1", timeout=10)
            response.raise_for_status()
            assert response.text.strip() == "Hello from /helloworld/v1"
            print(f"Hello World response: {response.text.strip()}")
        except BaseException as error:
            original_error = error
            raise
        finally:
            # Remove test resources
            print(f"Cleaning up test rApp: {rapp_id}")
            try:
                remove_sample(session, rapp_url, apps, core, chart, chart_bytes, acm_url, acm_auth)
            except (Exception, pytest.fail.Exception) as error:
                if original_error is None:
                    raise
                print(f"Cleanup also failed: {error}", file=sys.stderr)


def wait_for_acm_prime(session, url, auth):
    # rApp Manager may report PRIMED before ACM
    deadline = monotonic() + 180
    while monotonic() < deadline:
        response = session.get(url, auth=auth, timeout=10)
        response.raise_for_status()
        status = response.json()
        state, result = status["state"], status["stateChangeResult"]
        if (state, result) == ("PRIMED", "NO_ERROR"):
            return
        check_acm_result(url, status)
        sleep(2)
    pytest.fail(f"ACM did not finish priming: {url}")


def wait_for_acm_removal(session, url, auth):
    deadline = monotonic() + 45
    while monotonic() < deadline:
        response = session.get(url, auth=auth, timeout=10)
        if response.status_code == 404:
            return
        response.raise_for_status()
        check_acm_result(url, response.json())
        sleep(2)
    pytest.fail(f"ACM record still exists: {url}")


def check_acm_result(url, status):
    result = status["stateChangeResult"]
    if result in ("FAILED", "TIMEOUT"):
        messages = "; ".join(item["message"] for item in status.get("elements", {}).values() if item.get("message"))
        pytest.fail(f"ACM {status.get('deployState', status.get('state'))}/{result} at {url}: {messages or status.get('lastMsg')}")


def acm_instance(session, url, auth):
    response = session.get(url, auth=auth, timeout=10)
    if response.status_code == 404:
        return None
    response.raise_for_status()
    instance = response.json()
    assert instance["name"] == TEST_NAME, f"Refusing to remove a non-test ACM instance: {url}"
    check_acm_result(url, instance)
    return instance


def remove_sample(session, rapp_url, apps, core, chart, chart_bytes, acm_url, acm_auth):
    response = session.get(rapp_url, timeout=10)
    if response.status_code == 404:
        print("Test rApp not found; no rApp resources to remove")
        rapp = None
    else:
        response.raise_for_status()
        rapp = response.json()
        assert rapp["name"] == TEST_NAME and rapp["packageName"] == f"{TEST_NAME}.csar", "Not the test rApp package"
        for key in ("descriptor_id", "descriptor_invariant_id"):
            assert rapp["asdMetadata"][key] == str(uuid5(NAMESPACE_URL, TEST_NAME + "/" + key)), "Not the test rApp descriptor"

    composition_id = rapp.get("compositionId") if rapp else None
    if rapp and rapp["state"] in ("PRIMING", "DEPRIMING"):
        expected = "PRIMED" if rapp["state"] == "PRIMING" else "COMMISSIONED"
        rapp = wait_for_state(session, rapp_url, expected)
        composition_id = rapp.get("compositionId") or composition_id
    composition_url = f"{acm_url}/{composition_id}"

    # Undeploy and remove instances registered under the test package
    for instance_id, instance in ((rapp or {}).get("rappInstances") or {}).items():
        assert instance["rappInstanceId"] == instance_id
        assert instance["acm"]["instance"] == "k8s-instance" and not (instance.get("sme") or instance.get("dme")), "Not a test instance"
        instance_url = f"{rapp_url}/instance/{instance_id}"
        if instance["state"] == "DEPLOYING":
            instance = wait_for_state(session, instance_url, "DEPLOYED", acm=(composition_url, acm_auth))
        state = instance["state"]
        acm_id = instance["acm"].get("acmInstanceId")
        details = None
        if acm_id:
            assert composition_id, "Missing test composition ID"
            details = acm_instance(session, f"{composition_url}/instances/{acm_id}", acm_auth)
            if details:
                element_id = str(uuid5(NAMESPACE_URL, TEST_NAME + "/element"))
                elements = details["elements"]
                assert set(elements) == {element_id}, "Not the test ACM element"
                deployed_chart = elements[element_id]["properties"]["chart"]
                assert all(deployed_chart[key] == chart[key] for key in ("namespace", "releaseName", "chartId")), "Not the test Helm release"
        if state == "DEPLOYED":
            assert acm_id and details, "Missing deployed test ACM instance"
            print(f"Undeploying rApp instance: {instance_url}")
            print(
                f"    Console command: curl -X PUT {quote(instance_url)} "
                """-H 'Content-Type: application/json' -d '{"deployOrder": "UNDEPLOY"}'"""
            )
            print()
            response = session.put(instance_url, json={"deployOrder": "UNDEPLOY"}, timeout=120)
            if not response.ok:
                acm_instance(session, f"{composition_url}/instances/{acm_id}", acm_auth)
            response.raise_for_status()
        if state in ("DEPLOYED", "UNDEPLOYING"):
            print("Waiting for instance state: UNDEPLOYED")
            instance = wait_for_state(session, instance_url, "UNDEPLOYED", acm=(composition_url, acm_auth))
            acm_id = instance["acm"].get("acmInstanceId") or acm_id
        else:
            assert state == "UNDEPLOYED", f"Cannot remove test instance in state {state}"
        if acm_id:
            print(f"Waiting for ACM instance to be removed: {acm_id}")
            wait_for_acm_removal(session, f"{composition_url}/instances/{acm_id}", acm_auth)
        print(f"Deleting rApp instance: {instance_url}")
        print(f"    Console command: curl -X DELETE {quote(instance_url)}")
        print()
        session.delete(instance_url, timeout=15).raise_for_status()
        assert session.get(instance_url, timeout=10).status_code == 404

    print(f"Waiting for Helm workload {chart['releaseName']} to be removed")
    wait_for_workload(apps, core, chart["namespace"], chart["releaseName"], ready=False, timeout=120 if rapp else 5)

    # Deprime and remove rApp package
    if rapp and rapp["state"] == "PRIMED":
        assert composition_id, "Missing test composition ID"
        print(f"Waiting for ACM composition to be primed before depriming: {composition_id}")
        wait_for_acm_prime(session, composition_url, acm_auth)
        print(f"Depriming rApp: {rapp_url}")
        print(
            f"    Console command: curl -X PUT {quote(rapp_url)} "
            """-H 'Content-Type: application/json' -d '{"primeOrder": "DEPRIME"}'"""
        )
        print()
        session.put(rapp_url, json={"primeOrder": "DEPRIME"}, timeout=60).raise_for_status()
    if rapp:
        print("Waiting for rApp state: COMMISSIONED")
        wait_for_state(session, rapp_url, "COMMISSIONED")
    if composition_id:
        print(f"Waiting for ACM composition to be removed: {composition_id}")
        wait_for_acm_removal(session, composition_url, acm_auth)
    if rapp:
        print(f"Deleting rApp package: {rapp_url}")
        print(f"    Console command: curl -X DELETE {quote(rapp_url)}")
        print()
        session.delete(rapp_url, timeout=15).raise_for_status()
    assert session.get(rapp_url, timeout=10).status_code == 404

    # Remove test chart from ChartMuseum
    repository = chart["repository"]["address"]
    name, version = chart["chartId"]["name"], chart["chartId"]["version"]
    archive_url = f"{repository}/charts/{name}-{version}.tgz"
    response = session.get(archive_url, timeout=10)
    if response.status_code != 404:
        response.raise_for_status()
        assert response.content == chart_bytes, f"Refusing to remove a chart that differs from the test chart: {archive_url}"
        print(f"Removing test chart: {name}-{version}")
        print(f"    Console command: curl -X DELETE {quote(f'{repository}/api/charts/{name}/{version}')}")
        print()
        session.delete(f"{repository}/api/charts/{name}/{version}", timeout=10).raise_for_status()
    assert session.get(archive_url, timeout=10).status_code == 404
    print("Test rApp cleanup complete")


def test_sample_ics_packages(tmp_path):
    samples = Path(__file__).resolve().parents[1] / "rApps"
    for role in ("producer", "consumer"):
        print()
        print(f"Checking sample ICS {role} package: {samples / f'rapp-sample-ics-{role}.csar'}")
        with ZipFile(samples / f"rapp-sample-ics-{role}.csar") as package:
            template = json.loads(package.read(TEMPLATE))
            element, = template["elements"].values()
            chart = element["properties"]["chart"]
            assert chart["namespace"] == "onap"
            chart_id = chart["chartId"]
            artifact = f"Artifacts/Deployment/HELM/{chart_id['name']}-{chart_id['version']}.tgz"
            archive = package.extract(artifact, tmp_path)
            registration = json.loads(package.read(f"Files/Dme/info{role}s/ics-sample-{role}.json"))
        helm_command = ["helm", "template", chart["releaseName"], archive, "-n", chart["namespace"]]
        print(f"    Console command: {join(helm_command)}")
        print()
        manifest = check_output(helm_command, timeout=15)
        resources = {item["kind"]: item for item in yaml.safe_load_all(manifest) if item}
        assert "Secret" not in resources
        assert resources["Service"]["spec"]["type"] == "ClusterIP"

        # Verify Kafka authentication and access permissions
        print(f"Checking Kafka authentication and permissions for {role}")
        user = resources["KafkaUser"]
        assert user["spec"]["authentication"]["type"] == "tls"
        assert user["spec"]["authorization"]["type"] == "simple"
        topic_acl = user["spec"]["authorization"]["acls"][0]
        assert topic_acl["resource"] == {"type": "topic", "name": "oran-testbed-sample-ics"}
        assert topic_acl["operations"] == (["Write", "Describe"] if role == "producer" else ["Read", "Describe"])
        pod = resources["Deployment"]["spec"]["template"]["spec"]
        secrets = pod["volumes"][0]["projected"]["sources"]
        assert {source["secret"]["name"] for source in secrets} == {"onap-strimzi-cluster-ca-cert", user["metadata"]["name"]}
        # Verify Kafka topic configuration and ICS callbacks
        print(f"Checking Kafka topic and ICS callback configuration for {role}")
        if role == "producer":
            assert resources["KafkaTopic"]["metadata"]["name"] == topic_acl["resource"]["name"]
            assert registration["info_job_callback_url"] == "http://kafka-producer.onap.svc:8080/producer/job"
        else:
            assert "KafkaTopic" not in resources
            assert registration["job_result_uri"].startswith("http://kafka-consumer.onap.svc:8081/")
            assert registration["job_definition"]["deliveryInfo"]["bootStrapServers"] == "onap-strimzi-kafka-bootstrap.onap.svc:9093"
        print(f"Sample ICS {role} package checks passed")

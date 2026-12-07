## Non-RT RIC, N-Release

The Non-RT RIC, conceptualized by the O-RAN Alliance's Working Group 2 (WG2) [\[1\]][oran-wg2] and implemented by the O-RAN Software Community [\[2\]][oransc-nonrtric], facilitates strategic long-term planning and policy management in Radio Access Networks (RAN).

This automation tool is based on the N-Release of the Non-RT RIC. More information about these releases can be found at [\[3\]][oransc-releases].

## Usage

- **Installation Process**: Use `./full_install.sh` to get the Non-RT RIC running on the host machine. The installation process consists of the following steps.
  - Installs Docker, Kubernetes, and Helm if not previously installed.
  - Uses Helm to install the Non-RT RIC components.
  - Waits for the pods to be ready.
  - Builds and runs the control panel.
  - Opens the browser to the control panel's web interface.

- **Control Panel Access**: Access the control panel at `http://localhost:4200` in a web browser. Start with `./run_control_panel.sh`, stop with `./stop_control_panel.sh`, and check status with `./control_panel_is_running.sh`. Optionally, the mock control panel can be ran by instead running `./run_control_panel.sh mock`.
- **Start the Non-RT RIC**: The Kubernetes pods start automatically on system boot, however, to ensure that all the components are running and properly configured, use `./run.sh`.
- **Status**: Check on the pod statuses of the Non-RT RIC components with `kubectl get pods -A`, or by running the interactive pod manager (K9s) with `k9s -A` or `./start_k9s.sh`.
- **Logs**: From within K9s, use the `Arrow Keys` to highlight a pod, `Enter` to view the logs for the pod, `w` to wrap text, `Esc` to go back, `Ctrl+k` to restart a pod that isn't responding, and `s` to open a command line shell in the pod. The control panel output is displayed in the terminal and in `logs/controlpanel_stdout.txt`.
- **Uninstall**: Remove the Non-RT RIC with `./full_uninstall.sh`.


<details>
  <summary><b>View the list of Kubernetes pods running after the Non-RT RIC and sample rApps are installed.</b></summary>
  <hr>
  
The rApp rows are from separate deployments. The SME Invoker, Simple ICS, and Combined rows show Helm workloads only.

```console
$ kubectl get pods -A
NAMESPACE          NAME                                                READY   STATUS
istio-system       istio-ingressgateway-7c59b8b475-j8d82               1/1     Running
istio-system       istiod-549c47ffdd-dvkbh                             1/1     Running
kube-flannel       kube-flannel-ds-7m7zd                               1/1     Running
kube-system        coredns-674b8bbfcf-4vn89                            1/1     Running
kube-system        coredns-674b8bbfcf-k7rlh                            1/1     Running
kube-system        etcd-vmware-022                                     1/1     Running
kube-system        kube-apiserver-vmware-022                           1/1     Running
kube-system        kube-controller-manager-vmware-022                  1/1     Running
kube-system        kube-proxy-gvhc7                                    1/1     Running
kube-system        kube-scheduler-vmware-022                           1/1     Running
mariadb-operator   mariadb-operator-7c49dc889b-mvgpx                   1/1     Running
mariadb-operator   mariadb-operator-cert-controller-555b9d568c-cn4dl   1/1     Running
mariadb-operator   mariadb-operator-webhook-558568c787-sqd8x           1/1     Running
nonrtric           a1-sim-osc-0-7756867694-mw72p                       2/2     Running
nonrtric           a1-sim-osc-1-775ff747-cdlz2                         2/2     Running
nonrtric           a1-sim-std-0-75cd5d48c5-p5vdx                       2/2     Running
nonrtric           a1-sim-std-1-6457947b84-4lqq6                       2/2     Running
nonrtric           a1-sim-std2-0-7fd4898bf4-mkdzw                      2/2     Running
nonrtric           a1-sim-std2-1-67f59bfb67-2xlzr                      2/2     Running
nonrtric           capifcore-ccbfbff56-gnql7                           2/2     Running
nonrtric           controlpanel-56cf48cb74-nkjsh                       2/2     Running
nonrtric           dmaapadapterservice-0                               2/2     Running
nonrtric           dmeparticipant-587677f696-zlfrz                     2/2     Running
nonrtric           hello-world-chart-deployment-dd5f7dc47-5s8bm        2/2     Running (Hello World rApp)
nonrtric           hello-world-chart-deployment-dd5f7dc47-lhg8z        2/2     Running (Combined rApp)
nonrtric           hello-world-sme-invoker-deployment-778846cbc6-nqk9j 2/2     Running (Hello World SME Invoker rApp)
nonrtric           hello-world-sme-invoker-deployment-7cd4c66588-289v5 2/2     Running (Combined rApp)
nonrtric           informationservice-0                                2/2     Running
nonrtric           kafka-consumer-877df94d7-tmwzs                      2/2     Running (Simple ICS Consumer rApp)
nonrtric           kafka-producer-659d8dcc8f-g254m                     2/2     Running (Simple ICS Producer rApp)
nonrtric           nonrtricgateway-86d47b667c-pcmwc                    2/2     Running
nonrtric           oran-nonrtric-kong-647bb8bd4c-wcs5t                 3/3     Running
nonrtric           oran-nonrtric-postgresql-0                          2/2     Running
nonrtric           policymanagementservice-0                           2/2     Running
nonrtric           rappmanager-0                                       2/2     Running
nonrtric           servicemanager-6d68c57877-gh6cd                     2/2     Running
nonrtric           topology-7d86cfb845-hhpqk                           2/2     Running
onap               kafka-consumer-6dc94cdfcd-6krgk                     1/1     Running (Sample ICS Consumer rApp)
onap               kafka-producer-794df7885-5tdgx                      1/1     Running (Sample ICS Producer rApp)
onap               mariadb-galera-0                                    1/1     Running
onap               mariadb-galera-metrics-8485cb8d54-xtzb7             1/1     Running
onap               onap-cps-core-67f977b774-fzx65                      1/1     Running
onap               onap-cps-temporal-64d88ffcc4-5fqch                  1/1     Running
onap               onap-cps-temporal-db-0                              1/1     Running
onap               onap-dcae-ves-collector-5d7b77bf95-bhh5g            1/1     Running
onap               onap-ncmp-dmi-plugin-664784d768-d8l7c               1/1     Running
onap               onap-policy-apex-pdp-75498445cb-d752s               1/1     Running
onap               onap-policy-api-6d9d46f84b-4v25l                    1/1     Running
onap               onap-policy-clamp-ac-a1pms-ppnt-664757fb94-mx9dx    1/1     Running
onap               onap-policy-clamp-ac-http-ppnt-f65c6fc7c-bs4mv      1/1     Running
onap               onap-policy-clamp-ac-k8s-ppnt-78fb99b7db-frp2v      1/1     Running
onap               onap-policy-clamp-ac-kserve-ppnt-96bd46764-4qwft    1/1     Running
onap               onap-policy-clamp-ac-pf-ppnt-d69dcc66d-bmjzx        1/1     Running
onap               onap-policy-clamp-runtime-acm-6b79d6cd59-2dpqq      1/1     Running
onap               onap-policy-pap-67fcd9874d-59qfs                    1/1     Running
onap               onap-policy-postgres-primary-5fcc987884-gt27w       1/1     Running
onap               onap-policy-postgres-replica-55566db74b-d6x7f       1/1     Running
onap               onap-postgres-primary-757f57c74-tgvtx               1/1     Running
onap               onap-postgres-replica-66b479ddc6-mnzjn              1/1     Running
onap               onap-sdnc-0                                         1/1     Running
onap               onap-sdnc-ansible-server-6f6cbf88fd-gpdrv           1/1     Running
onap               onap-sdnc-web-5f896b94f-stbvc                       1/1     Running
onap               onap-strimzi-entity-operator-5fc7f8c6f-rp55b        2/2     Running
onap               onap-strimzi-onap-strimzi-broker-0                  1/1     Running
onap               onap-strimzi-onap-strimzi-controller-1              1/1     Running
openebs            openebs-localpv-provisioner-569b6d7f77-n7xxc        1/1     Running
smo                bundle-server-54cbbbc9d7-gd6zc                      1/1     Running
smo                dfc-0                                               2/2     Running
smo                focom-to-teiv-adapter-6ffc7446c8-p6rhh              1/1     Running
smo                influxdb2-0                                         1/1     Running
smo                kafka-client                                        1/1     Running
smo                kafka-producer-pm-json2influx-0                     1/1     Running
smo                kafka-producer-pm-json2kafka-0                      1/1     Running
smo                kafka-producer-pm-xml2json-0                        1/1     Running
smo                keycloak-649dd6dd8b-bf2tw                           1/1     Running
smo                keycloak-proxy-6b76854c98-xbg7d                     1/1     Running
smo                minio-0                                             1/1     Running
smo                minio-client                                        1/1     Running
smo                ncmp-to-teiv-adapter-8568c94dc6-hvd6z               1/1     Running
smo                opa-76849b588f-48lhx                                1/1     Running
smo                oran-smo-postgresql-0                               1/1     Running
smo                pm-producer-json2kafka-0                            2/2     Running
smo                pmlog-0                                             2/2     Running
smo                redpanda-console-5f867cf878-8n8vq                   1/1     Running
smo                topology-exposure-5c6d86795-qtnjx                   1/1     Running
smo                topology-ingestion-69bbddd8c7-7l7nj                 1/1     Running
strimzi-system     strimzi-cluster-operator-76dbc4446b-pvnfx           1/1     Running
```
  </pre>
</details>

## rApps

| rApp | What it does |
| --- | --- |
| Hello World rApp | Runs an HTTP service that returns a greeting |
| Sample ICS Producer rApp | Registers with the Information Coordination Service (ICS) and sends sample records to Kafka |
| Sample ICS Consumer rApp | Registers a subscription in ICS and reads the records from Kafka |

The sample images require AMD64. The full installer generates the CSAR packages and runs the tests. It does not leave any sample rApps running.

Run these commands from the Non-RT RIC directory:

```bash
# Select and deploy an rApp
./additional_scripts/install_rapp.sh

# Check rApp status
./additional_scripts/install_rapp.sh --status
```

Status lists instance IDs, lifecycle states, workloads, and readiness. It prints commands for viewing pod logs and calling the Hello World endpoint. Selecting the same running sample again reports its status.

Commissioning registers the CSAR with rApp Manager. Priming prepares the package for deployment. An instance can be undeployed and redeployed without removing the package.

```mermaid
flowchart TD
    A[Commission rApp package from CSAR] --> B[Prime rApp package]
    B --> C[Create rApp instance]
    C --> D[Deploy rApp instance]
    D --> E[Running workload]
    E --> F[Undeploy rApp instance]
    F -->|Redeploy| D
    F --> G[Remove rApp instance]
    G -->|Create another instance| C
    G -->|No instances remain| H[Deprime and remove rApp package]
```

<details>
<summary><b>Install from a CSAR and manage an instance</b></summary>

```bash
# Install a specific package
./additional_scripts/install_rapp.sh rApps/rapp-hello-world.csar
```

Use the instance ID from `--status` in the commands below. Remove the package only after removing its last instance.

```bash
# Undeploy the instance
./additional_scripts/install_rapp.sh --undeploy rapp-hello-world INSTANCE_ID
# Redeploy the same instance
./additional_scripts/install_rapp.sh --deploy rapp-hello-world INSTANCE_ID
# Remove the instance
./additional_scripts/install_rapp.sh --remove rapp-hello-world INSTANCE_ID
# Remove the package
./additional_scripts/install_rapp.sh --remove rapp-hello-world
```

A second argument to the install command can supply a JSON instance payload. Identical charts are kept for reuse. The samples use fixed workload names; only one instance of a sample can run at a time.

The unvalidated Simple ICS samples deploy only their Helm workloads by default. Their HTTP actions and DME registration require separate configuration. For the SME Invoker and Combined samples, Helm-only deployment requires a custom payload: `{"acm":{"instance":"k8s-instance"}}`. This payload does not run the other integrations.

</details>

<details>
<summary><b>Send records through the Sample ICS pair</b></summary>

Deploy the producer first and the consumer second. ICS connects the consumer's subscription to the producer. The apps use the existing secured Kafka broker and receive their own TLS credentials from Strimzi.

```bash
# Install the producer, then the consumer
./additional_scripts/install_rapp.sh rApps/rapp-sample-ics-producer.csar
./additional_scripts/install_rapp.sh rApps/rapp-sample-ics-consumer.csar

# Start reading the sample topic, then send three records
CONSUMER_IP=$(kubectl -n onap get service kafka-consumer -o jsonpath='{.spec.clusterIP}')
PRODUCER_IP=$(kubectl -n onap get service kafka-producer -o jsonpath='{.spec.clusterIP}')
curl -fsS "http://$CONSUMER_IP:8081/startConsumer/oran-testbed-sample-ics"
curl -fsS "http://$PRODUCER_IP:8080/publish/3/on/oran-testbed-sample-ics"

# Look for the three records
kubectl -n onap logs deployment/kafka-consumer | grep 'Message:'
```

Undeploy or remove the consumer before the producer. Removing the producer deletes the sample Kafka topic. Use the pair only when `type1` is not in use by another application. ICS retains the information type after removal.

</details>

Run `./run_tests.sh` to check the packages and run the isolated Hello World lifecycle test. Regenerate the packages with `./install_scripts/generate_sample_rapps.sh`.

Hello World serves HTTP directly. Its sample descriptor does not specify a CAPIF security method, so the default deployment does not register an SME API. An ACM failure can leave an instance in a state that [rApp Manager](https://docs.o-ran-sc.org/projects/o-ran-sc-nonrtric-plt-rappmanager/en/m-release/rappmanager-api.html) cannot remove. Check `--status` before retrying.

## Migration to Cilium

For instructions on migrating the cluster to Cilium, since the scripts behave the same, please see the Near-RT RIC [README.md](../Near-Real-Time-RIC/README.md#migration-to-cilium) document.

---

## References

1. Working Group 2: Non-Real-time RAN Intelligent Controller and A1 Interface Workgroup. O-RAN Alliance. [https://public.o-ran.org/display/WG2/Introduction][oran-wg2]
2. Non Realtime RAN Intelligent Controller. O-RAN Software Community. [https://docs.o-ran-sc.org/en/latest/projects.html#non-realtime-ran-intelligent-controller-nonrtric][oransc-nonrtric]
3. Release Notes. O-RAN Software Community. [https://docs.o-ran-sc.org/en/latest/release-notes.html][oransc-releases]

<!-- References -->

[oran-wg2]: https://public.o-ran.org/display/WG2/Introduction
[oransc-nonrtric]: https://docs.o-ran-sc.org/en/latest/projects.html#non-realtime-ran-intelligent-controller-nonrtric
[oransc-releases]: https://docs.o-ran-sc.org/en/latest/release-notes.html

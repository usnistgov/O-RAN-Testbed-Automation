## Near-RT RIC, N-Release

The Near-RT RIC, conceptualized by the O-RAN Alliance's Working Group 3 (WG3) [\[1\]][oran-wg3] and implemented by the O-RAN Software Community [\[2\]][oransc-nearrtric], enables dynamic management and optimization of Radio Access Networks (RAN).

This automation tool is based on the N-Release of the Near-RT RIC. More information about these releases can be found at [\[3\]][oransc-releases].

## Usage

- **Installation Process**: Use `./full_install.sh` to get the Near-RT RIC running on the host machine. The installation process consists of the following steps.
  - Installs Docker, Kubernetes, and Helm if not previously installed.
  - Uses Helm to install the RIC components.
  - Builds, installs, and configures the E2 Simulator (e2sim).
  - Connects the e2term pod to e2sim within the Near-RT RIC.
  - Installs and Configures the xApp manager (appmgr) to deploy a Hello World (hw-go) xApp.

- **Start the Near-RT RIC**: While the Kubernetes pods start automatically on system boot, the entire process of ensuring that the components are running, connected, and that the xApp is deployed can be re-executed with `./run.sh`.
- **Status**: Check on a pod's status with `kubectl get pods -A`, or by running the interactive pod manager (K9s) with `k9s -A` or `./start_k9s.sh`.
- **Logs**: From within K9s, use the `Arrow Keys` to highlight a pod, `Enter` to view the logs for the pod, `w` to wrap text, `Esc` to go back, `Ctrl+k` to restart a pod that isn't responding, and `s` to open a command line shell in the pod.
- **Uninstall**: Remove the Near-RT RIC with `./full_uninstall.sh`.

<details>
  <summary><b>View the list of Kubernetes pods running after the Near-RT RIC and xApps are installed.</b></summary>
  <hr>
  
```console
$ kubectl get pods -A
NAMESPACE      NAME                                                        READY   STATUS
kube-flannel   kube-flannel-ds-vnzpk                                       1/1     Running
kube-system    coredns-674b8bbfcf-9mhj2                                    1/1     Running
kube-system    coredns-674b8bbfcf-v4hlq                                    1/1     Running
kube-system    etcd-vmware-022                                             1/1     Running
kube-system    kube-apiserver-vmware-022                                   1/1     Running
kube-system    kube-controller-manager-vmware-022                          1/1     Running
kube-system    kube-proxy-tsh7t                                            1/1     Running
kube-system    kube-scheduler-vmware-022                                   1/1     Running
ricinfra       deployment-tiller-ricxapp-84b87b8c64-l9p5q                  1/1     Running
ricplt         deployment-ricplt-a1mediator-f4888dfd7-tzlrs                1/1     Running
ricplt         deployment-ricplt-alarmmanager-7f984cdf77-9bqnl             1/1     Running
ricplt         deployment-ricplt-appmgr-549d488cb8-6gz5g                   1/1     Running
ricplt         deployment-ricplt-e2mgr-7d9f845865-fn2pc                    1/1     Running
ricplt         deployment-ricplt-e2term-alpha-55ff9df9d9-mrk44             1/1     Running
ricplt         deployment-ricplt-o1mediator-6fb8f84c97-9k7nv               1/1     Running
ricplt         deployment-ricplt-rtmgr-d89d767d6-kpk62                     1/1     Running
ricplt         deployment-ricplt-submgr-5b8796c997-v99g6                   1/1     Running
ricplt         deployment-ricplt-vespamgr-848f7bb874-94f7f                 1/1     Running
ricplt         r4-influxdb-influxdb2-0                                     1/1     Running
ricplt         r4-infrastructure-kong-78657d8f48-wv7zz                     2/2     Running
ricplt         r4-infrastructure-prometheus-alertmanager-b9cc56766-hd87r   2/2     Running
ricplt         r4-infrastructure-prometheus-server-6476958975-tw7g4        1/1     Running
ricplt         statefulset-ricplt-dbaas-server-0                           1/1     Running
ricxapp        ricxapp-ad-84d9bd9695-vvbgc                                 1/1     Running
ricxapp        ricxapp-ad-cell-85c899f65c-n8gtd                            1/1     Running
ricxapp        ricxapp-hw-go-c84579888-k9sh7                               1/1     Running
ricxapp        ricxapp-hw-python-6dc58c6556-sx4t8                          1/1     Running
ricxapp        ricxapp-hw-rust-7698ccffbd-2k87h                            1/1     Running
ricxapp        ricxapp-kpimon-go-784fff684-b96zz                           1/1     Running
ricxapp        ricxapp-qp-64d9c9c978-lf64s                                 1/1     Running
ricxapp        ricxapp-rc-6db9dcd964-f6v45                                 1/1     Running
ricxapp        ricxapp-trafficxapp-7c46768578-tmbdb                        1/1     Running
```
  </pre>

</details>

---

## Custom SCTP E2 Termination Port

By default, the Near-RT RIC's E2 Terminator (`e2term`) listens on port `36422`. This can be changed by setting the `E2_TERM_PORT` variable in `full_install.sh`. If another RIC component is already using this port, set `E2_TERM_PORT_SUBSTITUTE` to update the conflicting component's port before changing `E2_TERM_PORT` to avoid port conflicts.

## Installing an xApp

By default, the Hello World Go xApp (hw-go) is installed automatically. Additional xApps can be installed to extend the functionality of the Near-RT RIC. Installing all additional xApps requires approximately 26 GB of additional disk space. For convenience, installation scripts for the following xApps are included:

- **KPI Monitoring xApp (kpimon)**:
  - Install with `./additional_scripts/install_xapp_kpi_monitor.sh`.
  - Patched to connect to the InfluxDB pod and write metrics to its database.
    - The xApp monitors connected E2 nodes and subscribes when their routes are ready. If newly connected E2 nodes are not automatically detected, restart the xApp by running the installation script again.
    - Metrics will be stored in the InfluxDB pod under `bucket=kpimon, org=influxdata` as `UeMetrics` and `cellMetrics` measurements. Access this data by opening the InfluxDB Client with `./additional_scripts/open_influxdb_client_shell.sh`.
  - Information about the xApp's debugging and usage can be found at [\[4\]][abdul-kpimon-go].
  - More information can be found in the documentation [\[5\]][kpimon-go-docs] and code [\[6\]][kpimon-go-code].
- **5G Cell Anomaly Detection xApp (ad-cell)**:
  - Install with `./additional_scripts/install_xapp_5g_cell_anomaly_detection.sh`.
  - As a prerequisite, the database must contain a sufficient amount of measurements.
  - The installer patches this xApp to use the RIC InfluxDB `kpimon` bucket and read from `cellMetrics` when the `g-nodeb` measurement is unavailable.
    - Because `cellMetrics` may not fully match the data expected by the original `g-nodeb` model, the adapter uses default values for unavailable inputs. For more reliable results, provide data that matches the fields expected by the xApp.
  - More information can be found in the documentation [\[7\]][ad-cell-docs] and code [\[8\]][ad-cell-code].
- **Anomaly Detection xApp (ad)**:
  - Install with `./additional_scripts/install_xapp_anomaly_detection.sh`.
  - Patched to support InfluxDB version 2._X_ instead of InfluxDB 1._X_.
  - The installer loads sample `UEReports` data into the `kpimon` bucket for the Traffic Steering sample flow. Direct use of live KPI data requires an adapter to the `UEReports` schema.
  - The xApp trains on the sample data and writes anomaly predictions to the `AD` measurement.
  - More information can be found in the documentation [\[9\]][ad-docs] and code [\[10\]][ad-code].
- **Quality of Experience Predictor xApp (qp)**:
  - Install with `./additional_scripts/install_xapp_qoe_predictor.sh`.
  - Patched to support InfluxDB version 2._X_ instead of InfluxDB 1._X_.
  - The installer loads sample `CellReports` data into the `kpimon` bucket. Together with `ad`'s `UEReports` data, this provides the sample schema expected by `qp`.
  - More information can be found in the documentation [\[11\]][qp-docs] and code [\[12\]][qp-code].
- **RIC Control xApp (rc)**:
  - Install with `./additional_scripts/install_xapp_ric_control.sh`.
  - More information can be found in the documentation [\[13\]][rc-docs] and code [\[14\]][rc-code].
- **Traffic Steering xApp (trafficxapp)**:
  - Install with `./additional_scripts/install_xapp_traffic_steering.sh`.
  - This xApp does not read InfluxDB directly. In the Traffic Steering sample flow, it receives anomaly updates from `ad` and prediction responses from `qp`.
  - More information can be found in the documentation [\[15\]][trafficxapp-docs] and code [\[16\]][trafficxapp-code].
- **Hello World Python xApp (hw-python)**:
  - Install with `./additional_scripts/install_xapp_hw-python.sh`.
  - More information can be found in the code [\[17\]][hw-python-code].
- **Hello World Rust xApp (hw-rust)**:
  - Install with `./additional_scripts/install_xapp_hw-rust.sh`.
  - More information can be found in the code [\[18\]][hw-rust-code].
 
## Uninstalling an xApp

To uninstall an xApp, run `./additional_scripts/uninstall_an_xapp.sh` which will prompt the user to select an xApp to uninstall.
Alternatively, xApps can be uninstalled manually by fetching the list of xApps with `dms_cli get_charts_list` and uninstalling an xApp with `dms_cli uninstall "NAME_OF_XAPP" ricxapp`.

## Migration to Cilium

The cluster is installed with Flannel as the default network plugin. There are several benefits of migrating to a security-enhanced network plugin like Cilium [\[19\]][cilium-io], for example, to monitor and regulate the network flows going in to and out of each pod using Cilium Hubble [\[20\]][cilium-hubble]. By default, pods can communicate with addresses outside the namespace (including the internet). Restricting this allows for better security and monitoring of the network flows. The following steps can be used to migrate the cluster to Cilium and apply policies that restrict such communications.

- **Install Cilium and Migrate Cluster Nodes**: Run `./additional_scripts/install_cilium_and_migrate_nodes.sh` to install Cilium and migrate each of the pods from the current network plugin to Cilium, then apply policies that restrict the pods from communicating with addresses outside the namespace.
  - For debugging purposes, the following files are generated in `$HOME/.kube/`:
    - `cilium-values-migration.yaml`: Contains the Cilium configuration values during migration.
    - `cilium-values-initial.yaml`: Contains the initial Cilium configuration values.
    - `cilium-values-final.yaml`: Contains the final Cilium configuration values.
- **Check Cilium Status**: Run `./additional_scripts/cilium_status.sh` to verify the status of Cilium. All indicators should display green.
- **List Cilium Policies**: Run `./additional_scripts/cilium_list_policies.sh` to list currently-active Cilium policies.
  - By default, the two policies are applied: `isolate-ric-communication` and `isolate-ricxapp-communication`. Both are defined in the YAML file: `$HOME/.kube/cilium-policy.yaml`.
- **Disable Policies**: Run `./additional_scripts/cilium_disable_policies.sh` to disable the currently-active policies. After running the script, pods will have restored internet access.
- **Enable Policies**: Run `./additional_scripts/cilium_enable_policies.sh` to re-enable the policies defined in `$HOME/.kube/cilium-policy.yaml`.
- **Check Policy Enforcement**: Run `./additional_scripts/cilium_check_enforcement.sh` to check which pod labels are enforced by the policies.
- **Visualize and Capture Network Flows**: Hubble can be used to monitor the network flows of the pods.
  - Run `./additional_scripts/hubble_capture.sh` to capture the network flows. The output will be saved to `logs/hubble_captured_flows.csv` with the following columns:
    - Timestamp (readable)
    - UNIX Epoch (seconds)
    - Summary
    - Is Reply
    - Source IP
    - Destination IP
    - Source Port
    - Destination Port
    - Source Pod
    - Destination Pod
    - Source Namespace
    - Destination Namespace
    - Protocol
    - Layer 4
  - Run `./additional_scripts/hubble_visualize.sh` to visualize the network flows using the Hubble UI.

<p align="center">
  <img src="../../Images/Cilium_Hubble_UI.png" alt="Hubble UI showing network flows" width="70%">
</p>

## References

1. Working Group 3: Near-Real-time RAN Intelligent Controller and E2 Interface Workgroup. O-RAN Alliance. [https://public.o-ran.org/display/WG3/Introduction][oran-wg3]
2. Near Realtime RAN Intelligent Controller. O-RAN Software Community. [https://docs.o-ran-sc.org/en/latest/projects.html#near-realtime-ran-intelligent-controller-ric][oransc-nearrtric]
3. Release Notes. O-RAN Software Community. [https://docs.o-ran-sc.org/en/latest/release-notes.html][oransc-releases]
4. Install KPI Monitoring & xApp RIC. Abdul Fikih Kurnia. [https://hackmd.io/@abdfikih/BkIeoH9D0][abdul-kpimon-go]
5. KPI Monitoring xApp documentation. O-RAN Software Community. [https://docs.o-ran-sc.org/projects/o-ran-sc-ric-app-kpimon/en/latest/overview.html][kpimon-go-docs]
6. KPI Monitoring xApp project page. O-RAN Software Community. [https://github.com/o-ran-sc/ric-app-kpimon-go][kpimon-go-code]
7. 5G Cell AD xApp documentation. O-RAN Software Community. [https://docs.o-ran-sc.org/projects/o-ran-sc-ric-app-ad/en/latest/overview.html][ad-cell-docs]
8. 5G Cell AD xApp project page. O-RAN Software Community. [https://github.com/o-ran-sc/ric-app-ad-cell][ad-cell-code]
9. AD xApp documentation. O-RAN Software Community. [https://docs.o-ran-sc.org/projects/o-ran-sc-ric-app-ad/en/latest/overview.html][ad-docs]
10. AD xApp project page. O-RAN Software Community. [https://github.com/o-ran-sc/ric-app-ad][ad-code]
11. QoE Predictor xApp documentation. O-RAN Software Community. [https://docs.o-ran-sc.org/projects/o-ran-sc-ric-app-qp/en/latest/overview.html][qp-docs]
12. QoE Predictor xApp project page. O-RAN Software Community. [https://github.com/o-ran-sc/ric-app-qp][qp-code]
13. RIC Control xApp documentation. O-RAN Software Community. [https://docs.o-ran-sc.org/projects/o-ran-sc-ric-app-rc/en/latest/overview.html][rc-docs]
14. RIC Control xApp project page. O-RAN Software Community. [https://github.com/o-ran-sc/ric-app-rc][rc-code]
15. Traffic Steering xApp documentation. O-RAN Software Community. [https://docs.o-ran-sc.org/projects/o-ran-sc-ric-app-ts/en/latest/user-guide.html][trafficxapp-docs]
16. Traffic Steering xApp project page. O-RAN Software Community. [https://github.com/o-ran-sc/ric-app-ts][trafficxapp-code]
17. HW Python xApp project page. O-RAN Software Community. [https://github.com/o-ran-sc/ric-app-hw-python][hw-python-code]
18. HW Rust xApp project page. O-RAN Software Community. [https://github.com/o-ran-sc/ric-app-hw-rust][hw-rust-code]
19. eBPF-based Networking, Observability, Security. Cilium. [https://cilium.io][cilium-io]
20. Hubble - Network, Service & Security Observability for Kubernetes using eBPF. Hubble. [https://cilium.io/hubble][cilium-hubble]

<!-- References -->

[oran-wg3]: https://public.o-ran.org/display/WG3/Introduction
[oransc-nearrtric]: https://docs.o-ran-sc.org/en/latest/projects.html#near-realtime-ran-intelligent-controller-ric
[oransc-releases]: https://docs.o-ran-sc.org/en/latest/release-notes.html
[kpimon-go-code]: https://github.com/o-ran-sc/ric-app-kpimon-go
[kpimon-go-docs]: https://docs.o-ran-sc.org/projects/o-ran-sc-ric-app-kpimon/en/latest/overview.html
[abdul-kpimon-go]: https://hackmd.io/@abdfikih/BkIeoH9D0
[ad-cell-code]: https://github.com/o-ran-sc/ric-app-ad-cell
[ad-cell-docs]: https://docs.o-ran-sc.org/projects/o-ran-sc-ric-app-ad/en/latest/overview.html
[ad-code]: https://github.com/o-ran-sc/ric-app-ad
[ad-docs]: https://docs.o-ran-sc.org/projects/o-ran-sc-ric-app-ad/en/latest/overview.html
[qp-code]: https://github.com/o-ran-sc/ric-app-qp
[qp-docs]: https://docs.o-ran-sc.org/projects/o-ran-sc-ric-app-qp/en/latest/overview.html
[rc-code]: https://github.com/o-ran-sc/ric-app-rc
[rc-docs]: https://docs.o-ran-sc.org/projects/o-ran-sc-ric-app-rc/en/latest/overview.html
[trafficxapp-code]: https://github.com/o-ran-sc/ric-app-ts
[trafficxapp-docs]: https://docs.o-ran-sc.org/projects/o-ran-sc-ric-app-ts/en/latest/user-guide.html
[hw-python-code]: https://github.com/o-ran-sc/ric-app-hw-python
[hw-rust-code]: https://github.com/o-ran-sc/ric-app-hw-rust
[ocudu-lim]: https://ocudu.gitlab.io/ocudu_docs/tutorials/near-rt-ric/#limitations
[cilium-io]: https://cilium.io
[cilium-hubble]: https://cilium.io/hubble

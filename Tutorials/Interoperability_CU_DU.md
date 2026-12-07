# Testbed Interoperability

## Table of Contents

- [Tested Interoperability Scenarios](#tested-interoperability-scenarios)
- [CU/DU Interoperability](#cudu-interoperability)
  - [Prepare the Testbed](#prepare-the-testbed)
  - [Connect to FlexRIC](#connect-to-flexric)
  - [OCUDU CU with Duranta DUs](#ocudu-cu-with-duranta-dus)
    - [Configure the CU and DUs](#configure-the-cu-and-dus)
    - [Start the CU, DUs, and UE](#start-the-cu-dus-and-ue)
  - [Duranta CU with OCUDU DUs](#duranta-cu-with-ocudu-dus)
    - [Configure the CU, DUs, and ZeroMQ](#configure-the-cu-dus-and-zeromq)
    - [Start the CU, Channel Emulator, DUs, and UE](#start-the-cu-channel-emulator-dus-and-ue)
  - [Verify Connectivity](#verify-connectivity)
  - [Results and Limitations](#results-and-limitations)

## Tested Interoperability Scenarios

| Interface | Components | Configuration and Testing |
|-----------|------------|---------------------------|
| Uu | srsRAN_4G UE and OCUDU (ZeroMQ) | [UE configuration and connectivity](OCUDU_gNB_N_UEs_Grafana_Traffic.md#start-the-testbed) |
| Uu | Duranta UE with OCUDU (ZeroMQ) or Duranta (RF simulator) | [UE selection](../Next_Generation_Node_B/README.md#duranta-ue-interoperability), [handover tutorial](Handover_Scenario_OCUDU.md) |
| NG | OCUDU or Duranta CU with Open5GS | [5G Core configuration](../5G_Core_Network/README.md#usage), [connectivity checks](#verify-connectivity) |
| F1 | OCUDU CU and DUs, or Duranta CU and DUs | [OCUDU split deployment](../Next_Generation_Node_B/README.md#simulating-multiple-ues-and-cells-with-a-zeromq-channel-emulator), [Duranta split deployment](../OpenAirInterface_Testbed/Next_Generation_Node_B/README.md#split-cu-du-deployment) |
| F1 | OCUDU CU and Duranta DUs | [This tutorial](#ocudu-cu-with-duranta-dus) |
| F1 | Duranta CU and OCUDU DUs | [This tutorial (partial)](#duranta-cu-with-ocudu-dus) |
| E2 | OCUDU and O-RAN SC Near-RT RIC | [KPM monitoring](OCUDU_gNB_N_UEs_RIC_xApp.md#o-ran-sc-near-rt-ric-with-kpm-xapp) |
| E2 | OCUDU and FlexRIC | [KPM monitoring](OCUDU_gNB_N_UEs_RIC_xApp.md#flexric-with-kpm-xapp) |
| E2 | Hybrid Duranta and OCUDU CU/DU deployments with FlexRIC | [KPM results and limitations](#results-and-limitations) |
| E2 | Duranta or OCUDU CU with FlexRIC | [Inter-DU handover](Handover_Scenario_OCUDU.md) |
| A1 | O-RAN SC Non-RT RIC and A1 simulators | [A1 policy tests](../RAN_Intelligent_Controllers/Non-Real-Time-RIC/tests/test_a1_policy.py) |
| O1 | OCUDU and its O1 adapter | [NETCONF access](../Next_Generation_Node_B/README.md#o1-interface) |

## CU/DU Interoperability

The following procedures demonstrate interoperability between the Duranta and OCUDU Central Units (CUs) and Distributed Units (DUs). Each configuration consists of one CU, two DUs, and one UE. All components run on the same host. The CU connects to the Open5GS 5G Core Network, and the DUs communicate with the UE through the Duranta RF simulator or ZeroMQ.

### Prepare the Testbed

1. Install [Open5GS](../5G_Core_Network/README.md#usage), [OCUDU](../Next_Generation_Node_B/README.md#usage), [Duranta (OpenAirInterface)](../OpenAirInterface_Testbed/README.md#usage), FlexRIC, and the UEs. Run one scenario at a time on a dedicated testbed because the scenarios reuse addresses and ports.
2. Save any configurations you want to keep. From the repository root, generate configurations for cells 1 and 2 and UE 1. Run the generators before editing the files below because they overwrite the generated configurations.

    ```console
    ./generate_configurations.sh --cells 1,2 --ues 1
    ./OpenAirInterface_Testbed/generate_configurations.sh --cells 1,2 --ues 1
    ```

3. Use default band n3, 20 MHz bandwidth, and one antenna. The UE needs the same radio band, carrier frequency, and bandwidth as its serving DU to find and use the cell. Keep the network identity (PLMN), tracking area code (TAC), slice, and data network name (DNN) consistent with the [Open5GS and UE settings](../5G_Core_Network/README.md#accessing-subscriber-data).
4. Start Open5GS with `./5G_Core_Network/run.sh`. In the OCUDU split configurations, set `log.all_level` to `info` to see F1 Setup and cell activation in the logs.

### Connect to FlexRIC

Configure the CU and DUs to connect independently to FlexRIC at `127.0.0.1:36421`. This lets FlexRIC collect key performance measurements (KPMs) from the component that measures them. A DU without an attached UE can still send cell-level measurements, but has no UE-level measurements for that cell.

- **Duranta:** In the split configuration's `e2_agent` section, set `near_ric_ip_addr` to `127.0.0.1` and retain the generated `sm_dir`. Leave this section disabled on Duranta DU 2 in the first scenario, as described below. See [Duranta split configuration](../OpenAirInterface_Testbed/Next_Generation_Node_B/README.md#split-cu-du-deployment).
- **OCUDU:** In the `e2` section, set `addrs` to `127.0.0.1`, `port` to `36421`, and `e2sm_kpm_enabled` to `true`. Set `enable_cu_cp_e2` to `true` on the CU or `enable_du_e2` to `true` on each DU. Set `bind_addrs` to the node's local split address. See [OCUDU E2 configuration](../Next_Generation_Node_B/README.md#e2-interface).

Start FlexRIC before the CU and DUs:

```console
./OpenAirInterface_Testbed/RAN_Intelligent_Controllers/Flexible-RIC/run.sh
```

### OCUDU CU with Duranta DUs

```mermaid
flowchart TD
    core["Open5GS"] <-->|NG| cu["OCUDU CU"]
    cu <-->|F1| du1["Duranta DU 1"]
    cu <-->|F1| du2["Duranta DU 2"]
    du1 <-->|Uu| ue["Duranta UE"]
```

#### Configure the CU and DUs

Use the standard Duranta RF simulator. Confirm that `configs/radio_type.txt` contains `SIMU` in both `OpenAirInterface_Testbed/Next_Generation_Node_B` and `OpenAirInterface_Testbed/User_Equipment`.

In `Next_Generation_Node_B/configs/split_cu.yaml`, check that `cu_cp.f1ap.bind_addrs` and `cu_up.f1u.socket[0].bind_addr` both use `127.0.0.100`. In `OpenAirInterface_Testbed/Next_Generation_Node_B/configs/split_du1.conf` and `split_du2.conf`, set `MACRLCs.remote_n_address` to that address so both DUs send F1 signaling and traffic to OCUDU instead of the normal Duranta CU at `127.0.0.3`. Keep both F1-U ports at `2152`.

In both DU files, set `gNB_ID = 411;` to match the CU. Each DU needs a distinct local F1 address so both can use the same port, and a distinct DU ID and NR Cell Identity (NCI) so the CU can tell the DUs and cells apart. Use a different physical cell ID (PCI) for each cell so the UE can distinguish them on the radio interface.

| Setting | DU 1 | DU 2 |
|---------|------|------|
| `gNB_DU_ID` | `0x1L` | `0x2L` |
| `MACRLCs.local_n_address` | `127.0.0.101` | `127.0.0.102` |
| `nr_cellid` | `6733824L` | `6733825L` |
| `physCellId` | `0` | `1` |
| RF simulator TCP port | `4043` | `4044` |

The OCUDU CU checks that the first `gnb_id_bit_length` bits of the 36-bit cell identity match its gNB ID. For gNB ID `411` and length `22`, the cell identities above use sectors `0` and `1`. If you change the CU's gNB ID or its length, recalculate the cell identities as `(gnb_id << (36 - gnb_id_bit_length)) | sector_id`.

Comment out the `e2_agent` section in `split_du2.conf`. In this pairing, DU 2 receives the F1 Setup Response, but the softmodem exits when the E2 agent fails the `mcc > 0` assertion. Disabling E2 on DU 2 lets its cell run while the CU and DU 1 still report measurements.

#### Start the CU, DUs, and UE

Start the CU and wait for it to connect to the 5G Core Network. Start DU 1 in another terminal:

```console
./Next_Generation_Node_B/run_split_cu.sh
./OpenAirInterface_Testbed/Next_Generation_Node_B/run_split_du.sh 1
```

DU 1 starts as an RF simulator server on port 4043. Run DU 2 as a server on port 4044 so the UE can select either cell without sharing one RF simulator connection between the DUs. The normal launcher makes DU 2 a client, so start the installed softmodem directly in a separate terminal:

```bash
cd OpenAirInterface_Testbed/Next_Generation_Node_B/openairinterface5g/cmake_targets/ran_build/build
sudo ./nr-softmodem -O ../../../../configs/split_du2.conf --rfsim '--rfsimulator.[0].serveraddr' server '--rfsimulator.[0].serverport' 4044 '--rfsimulator.[0].options' chanmod '--gNBs.[0].min_rxtxtime' 6 -E
```

The `--external-cu` option to `run_split_du.sh` only applies when the Duranta ZeroMQ channel emulator is enabled. In that mode it skips the check that can start a Duranta CU automatically. It does not set the CU address and is not needed for the RF simulator.

From the repository root, start the UE. The launcher gives it a network namespace and connects it to DU 1 on port 4043:

```console
./OpenAirInterface_Testbed/User_Equipment/run.sh 1
```

To use DU 2 instead, stop the UE and add `rfsimulator = ({ serverport = 4044; });` to `OpenAirInterface_Testbed/User_Equipment/configs/ue1.conf`, or change the port in the existing section. Start the same UE again. Both DUs stay connected to the CU, but the UE uses only one cell at a time.

### Duranta CU with OCUDU DUs

```mermaid
flowchart TD
    core["Open5GS"] <-->|NG| cu["Duranta CU"]
    cu <-->|F1| du1["OCUDU DU 1"]
    cu <-->|F1| du2["OCUDU DU 2"]
    du1 <-->|Uu| ue["srsRAN_4G UE"]
```

#### Configure the CU, DUs, and ZeroMQ

Use the NIST ZeroMQ channel emulator generated for cells 1 and 2. It provides a radio path from each DU to UE 1. The bundled OCUDU ZeroMQ broker in the testbed supports only one cell. Use the srsRAN_4G UE for this procedure. The RF simulator build of the Duranta UE lacks the ZeroMQ device library needed for this setup.

In `OpenAirInterface_Testbed/Next_Generation_Node_B/configs/split_cu.conf`, check `local_s_address = "127.0.0.3";`. In `Next_Generation_Node_B/configs/split_du1.yaml` and `split_du2.yaml`, set `f1ap.addrs` to `127.0.0.3` so each DU finds the Duranta CU. Set `gnb_id` to `3584` with `gnb_id_bit_length: 22` to match the CU's `gNB_ID = 0xe00;`. The sector ID distinguishes the cells within that gNB ID.

| Setting | DU 1 | DU 2 |
|---------|------|------|
| `gnb_du_id` | `1` | `2` |
| `f1ap.bind_addrs` and `f1u.socket[0].bind_addr` | `127.0.0.101` | `127.0.0.102` |
| `cell_cfg.pci` and `cell_cfg.sector_id` | `0` | `1` |
| NR Cell Identity | `58720256` | `58720257` |
| ZeroMQ transmit and receive ports | `2000`, `2001` | `2002`, `2003` |

Keep the generated ZeroMQ addresses, ports, and sample rate. Each DU uses its own port pair to reach the channel emulator. The UE launcher creates the `ue1` network namespace; its generated configuration transmits on port 2101 and receives from the emulator on port 2100 through the host end of the virtual Ethernet link.

In the Duranta CU's `gNBs` entry, set `enable_sdap = 0;`. The srsRAN_4G UE used here rejects the default downlink Service Data Adaptation Protocol (SDAP) header. Removing the header lets the UE establish a PDU session and obtain an IP address. It does not restore traffic to the core: Duranta then sends uplink N3 packets without the PDU Session Container that carries the QoS Flow Identifier (QFI). Open5GS drops those packets as `Off-filter G-PDU`, even though F1-U carries data between CU and DU.

#### Start the CU, Channel Emulator, DUs, and UE

From the repository root, start the CU and wait for its connection to Open5GS. Start the channel emulator before either DU, then use separate terminals for the DUs and UE:

```console
./OpenAirInterface_Testbed/Next_Generation_Node_B/run_split_cu.sh
./Next_Generation_Node_B/install_scripts/run_zmq_channel_emulator.sh
./Next_Generation_Node_B/run_split_du.sh 1
./Next_Generation_Node_B/run_split_du.sh 2
./User_Equipment/run.sh 1
```

The emulator starts without a GUI, and the generated channel settings favor cell 1. To use cell 2, stop the UE and run `./Next_Generation_Node_B/additional_scripts/run_interactive_channel_emulator.sh`. Select cell 1 and UE 1, then disable that path. Leave the path between cell 2 and UE 1 enabled. If you started the [optional GUI](../Next_Generation_Node_B/README.md#control-the-channel-emulator), use **Enable path** to make the same change. Restart the UE to select cell 2 without handover.

### Verify Connectivity

1. Check the CU and DU logs for an `F1 Setup Response` or `F1SetupResponse` for each DU. On each DU, check for cell activation and use the UE log to check synchronization, registration, and PDU session establishment. Look for the initial uplink RRC message in the F1 logs to confirm which DU served the UE.
2. Open the UE's network namespace with `./OpenAirInterface_Testbed/User_Equipment/additional_scripts/open_ue_shell.sh 1` for Duranta or `./User_Equipment/additional_scripts/open_ue_shell.sh 1` for srsRAN_4G. From the UE shell, ping the Open5GS gateway. Use the configured gateway address if it differs from the default below.

   ```console
   ping -c 4 -W 2 10.45.0.1
   ```

   From the host, run the same ping command with the IPv4 address assigned to the UE's PDU session. F1-U carries user data between the CU and DU, while N3 carries it between the CU and the core. To check F1-U separately, look for GTP-U packets on UDP port `2152` between the CU and DU F1-U addresses during the pings.
3. Run the [FlexRIC KPM Monitor](../OpenAirInterface_Testbed/RAN_Intelligent_Controllers/Flexible-RIC/README.md#running-an-xapp). Check `Connected E2 nodes` for the node count and `E2 node:` in the reports for the source of each measurement. An E2 connection alone does not establish that the node is reporting measurements.

   ```console
   ./OpenAirInterface_Testbed/RAN_Intelligent_Controllers/Flexible-RIC/run_xapp_kpm_moni.sh
   ```

<details>
  <summary><b>OCUDU CU and Duranta DUs: F1 Setup, UE traffic, and KPM reports</b></summary>

OCUDU CU log, with timestamps and log prefixes omitted:

```console
Tx PDU du=1 tid=1: F1SetupResponse
Tx PDU du=2 tid=1: F1SetupResponse
Rx PDU du=1 tid=0 du_ue=413: InitialULRRCMessageTransfer
Rx PDU du=2 tid=0 du_ue=3321: InitialULRRCMessageTransfer
```

The first UE connection used DU 1 and received the following address:

```console
Received PDU Session Establishment Accept, UE IPv4: 10.45.0.2
```

Ping statistics from that connection, from the UE to the core and then from the host to the UE:

```console
4 packets transmitted, 4 received, 0% packet loss, time 3003ms
4 packets transmitted, 4 received, 0% packet loss, time 2999ms
```

FlexRIC KPM Monitor excerpts from the first UE connection:

```console
Connected E2 nodes = 2
E2 node: gNB:411
E2 node: DU:1
```

After the UE restarted on port 4044, it also exchanged traffic through DU 2. The second DU's E2 agent was disabled for both connections.

</details>

<details>
  <summary><b>Duranta CU and OCUDU DUs: cell activation, KPM reports, and N3 error</b></summary>

OCUDU DU 1 and DU 2 logs, respectively:

```console
Rx PDU du=1 tid=0: F1SetupResponse
Cell was activated
```

```console
Rx PDU du=2 tid=0: F1SetupResponse
Cell was activated
```

srsRAN_4G UE output on cell 1:

```console
RRC Connected
PDU Session Establishment successful. IP: 10.45.0.3
```

FlexRIC KPM Monitor excerpts:

```console
Connected E2 nodes = 3

E2 node: CU:3584
DRB.PdcpSduVolumeDL = 0 [Mb]

E2 node: DU:2
RRU.PrbAvailDl = 106

E2 node: DU:1
UE ID type = gNB-DU, gnb_cu_ue_f1ap = 1
```

Open5GS User Plane Function (UPF) log during the uplink ping:

```console
[DROP] Off-filter G-PDU [TEID:0xd366 QFI:0] from [127.0.0.1]
```

With only the cell 2 radio path enabled in a separate run, the UE also registered and established a PDU session. The same UPF error prevented ping replies.

</details>

### Results and Limitations

| Check | OCUDU CU with two Duranta DUs | Duranta CU with two OCUDU DUs |
|-------|-------------------------------|-------------------------------|
| F1 Setup and cells | Both DUs connected and served the UE in separate runs | Both DUs connected and activated their cells |
| UE registration and PDU session | Both cells, one at a time | Both cells, one at a time, with SDAP headers disabled |
| User-plane traffic | Ping replies in both directions through each cell | F1-U data observed; no end-to-end ping replies because of the N3 uplink limitation |
| E2SM-KPM | Reports from the CU and DU 1; E2 disabled on DU 2 | Reports from the CU and both DUs; cell-level reports from the DU without a UE |

With one Duranta DU, the OCUDU CU pairing also passes traffic in both directions over the RF simulator and reports KPMs from both E2 nodes.

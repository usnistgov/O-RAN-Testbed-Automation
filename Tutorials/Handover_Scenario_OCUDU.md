
# UE Handover Tutorial Using OCUDU and FlexRIC

## Table of Contents

- [1. Overview](#1-overview)
  - [Objectives](#objectives)
- [2. Testbed Architecture](#2-testbed-architecture)
- [3. Repository Structure](#3-repository-structure)
- [4. Configure the Target Cells](#4-configure-the-target-cells)
- [5. Handover Scenario OpenAirInterface](#5-handover-scenario-openairinterface)
  - [Verify the Handover](#verify-the-handover)
  - [E2SM-RC controlled Handover](#e2sm-rc-controlled-handover)
- [6. Handover Scenario OCUDU](#6-handover-scenario-ocudu)
  - [Console Output](#console-output)
  - [Validate Handover Execution](#validate-handover-execution)
  - [Observe Handover](#observe-handover)
    - [CU Logs](#cu-logs)
    - [UE1 Logs](#ue1-logs)
    - [UE2 Logs](#ue2-logs)
- [7. Troubleshooting](#7-troubleshooting)
- [8. Conclusion](#8-conclusion)

## 1. Overview

This tutorial presents a practical workflow for configuring, executing, monitoring, and troubleshooting UE handover in a 5G Open RAN testbed using OCUDU and FlexRIC.

The testbed uses a split gNB architecture consisting of one Central Unit (CU), two Distributed Units (DUs), and two User Equipments (UEs). Both DUs are connected to the same CU and operate as neighboring NR cells. FlexRIC provides the Near-RT RIC functionality, while a handover-trigger xApp sends E2 Service Model (E2SM)-RAN Control (RC) requests to initiate UE handover between the two DUs.
The testbed also uses a ZeroMQ (ZMQ) channel emulator to provide the radio interface between the UEs and the NR cells. The channel emulator allows the radio propagation conditions, including path loss, to be configured during testing.


### Objectives

- Configure two neighboring NR cells.
- Start the OCUDU CU and DUs.
- Establish the E2 connection with FlexRIC.
- Launch the handover-trigger xApp.
- Send a handover request to a target cell.
- Verify handover execution using CU/DU logs and UE connectivity.
- Troubleshoot unsuccessful RC control requests.

## 2. Testbed Architecture

```mermaid
flowchart TB
    RIC["FlexRIC<br/>Near-RT RIC"]
    XAPP["Handover xApp"]
    CU["OCUDU CU<br/>Mobility Management"]
    DU1["DU1<br/>Cell A"]
    DU2["DU2<br/>Cell B"]
    UE["UE"]

    XAPP -->|RC Control Request| RIC
    RIC -->|E2 Interface| CU
    CU -->|F1 Interface| DU1
    CU -->|F1 Interface| DU2
    DU1 --> UE
    DU2 --> UE
```


## 3. Repository Structure

```text
O-RAN-Testbed-Automation/
├── Next_Generation_Node_B/
│   ├── configs/
│   │   ├── split_cu.yaml
│   │   ├── split_du1.yaml
│   │   └── split_du2.yaml
│   └── logs/
│       ├── split_cu.log
│       ├── split_du1.log
│       └── split_du2.log
└── OpenAirInterface_Testbed/
    └── RAN_Intelligent_Controllers/
        └── Flexible-RIC/
            ├── flexric/
            └── additional_scripts/
                ├── run_xapp_handover_trigger.sh
                └── run_interactive_handover.sh
```

## 4. Configure the Target Cells
The handover testbed consists of two OCUDU Distributed Units (DUs) connected to a common Central Unit (CU). Each DU hosts one NR cell, and the cells are configured as follows:


### Handover Operation

| UE  | Source DU | Target DU | Source PCI | Target PCI |  
|-----|-----------|-----------|:----------:|:----------:|
| UE1 | DU1  (`6733824`)     | DU2         | 0          | 1          | 
| UE2 | DU2  (`6733825`)     | DU1         | 1          | 0          |

## 5. Handover Scenario OpenAirInterface
The testbed consists of a 5G Core Network, a gNodeB, two UEs, and FlexRIC. To run handover scenario run `run_handover_scenario.sh`.

 ```bash 
 cd ~/o-ran-testbed-init/OpenAirInterface_Testbed
 ./run_handover_scenario.sh
```
Then in the terminal type `ci trigger_f1_ho 1` to trigger a handover from source DU to the target DU.

```bash
Starting telnet session to CU...
    Type 'help' for a list of commands.
    Type 'ci trigger_f1_ho 1' to trigger a handover for UE 1 from DU 1 to DU 2.

Connected to the CU telnet session.
   module 0 = telnet:
      telnet [get set] debug <value>
      telnet [get set] prio <value>
      telnet [get set] loopc <value>
      telnet [get set] loopd <value>
      telnet [get set] phypb <value>
      telnet [get set] hsize <value>
      telnet [get set] hfile <value>
      telnet [get set] logfile <value>
      telnet redirlog [here,file,off]
      telnet param [prio]
      telnet history [list,reset]
   module 1 = softmodem:
      softmodem show loglvl|thread|config
      softmodem log (enter help for details)
      softmodem thread (enter help for details)
      softmodem exit 
      softmodem restart 
   module 2 = loader:
      loader [get set] mainversion <value>
      loader [get set] defpath <value>
      loader [get set] maxshlibs <value>
      loader [get set] numshlibs <value>
      loader show [params,modules]
   module 3 = measur:
      measur show groups | <group name> | inq
      measur cpustats [enable | disable]
      measur async [enable | disable]
   module 4 = ci:
      ci get_single_rnti 
      ci force_reestab [rnti(hex,opt)]
      ci get_reestab_count [rnti(hex,opt)]
      ci force_ue_release [rnti(hex,opt)]
      ci force_ul_failure [rnti(hex,opt)]
      ci trigger_f1_ho [rrc_ue_id(int,opt)]
      ci fetch_du_by_ue_id [rrc_ue_id(int,opt)]
      ci get_current_bwp [rnti(hex,opt)]
      ci trigger_bwp_switch newBWPId [rnti(hex,opt)]
      ci trigger_n2_ho [neighbour_pci(uint32_t),ueId(uint32_t)]
      ci set_pusch_target_snr [somelongSNR(dec)]
      ci pdu_session_release [gNB_ue_ngap_id(int,opt)]
   module 5 = o1:
      o1 stats 
      o1 config []
      o1 bwconfig 
      o1 stop_modem 
      o1 start_modem 
      o1 remove_mac_ues 
softmodem_gnb> ci trigger_f1_ho 1
RRC F1 handover triggered for UE 1
softmodem_gnb> ci trigger_f1_ho 2
RRC F1 handover triggered for UE 2

```
### Verify the Handover
To verify the handover, see the component logs or use `./run_handover_scenario.sh show` to start each component in its own terminal instance.
See the UE logs for the RRC reconfiguration procedure. Check the CU logs for the handover acknowledgment and receipt of the RRC reconfiguration completion message, successful completion of the target-side handover routine, and release of the source DU UE context.

#### Example Output

  <img src="assets/oai-handover-2.png" alt="Example Output" width="100%">
  
### E2SM-RC controlled Handover
To trigger E2SM-RC controlled handover start the testbed by running `./run_handover_scenario.sh show`. In another terminal start the xApp.
```bash 
o-ran-testbed-init/OpenAirInterface_Testbed/RAN_Intelligent_Controllers/Flexible-RIC/additional_scripts$ ./run_xapp_handover_trigger.sh
```
And then trigger the handover by running the script `./run_interactive_handover.sh`
This command will list the available UEs with their respective cells. Then type UE number for handover and target DU number.

```bash 
/o-ran-testbed-init/OpenAirInterface_Testbed/RAN_Intelligent_Controllers/Flexible-RIC/additional_scripts$ ./run_interactive_handover.sh 
Use CU log to determine current UE IDs?
1: OCUDU
2: OpenAirInterface
3: No
Selection: 2
Please enter the current CU UE ID.
Available DUs/cells: 1 2
Enter q at either prompt to exit.

DU 1 UEs: 1
DU 2 UEs: 2

Target UE number (Enter to refresh): 1
Target DU/cell number: 2
Successfully requested handover for UE 1 to DU 2.

DU 1 UEs: 1
DU 2 UEs: 2

Target UE number (Enter to refresh): 2
Target DU/cell number: 1
Successfully requested handover for UE 2 to DU 1.

DU 1 UEs: 1
DU 2 UEs: 2
```
#### Verify Handover
To verify the handover see the xApp terminal if it acknowledges the handover request. Then check UE logs for the RRC reconfiguration procedure. The CU logs confirm handover acknowledgment and receipt of the RRC reconfiguration completion message, successful completion of the target-side handover routine, and release of the source DU UE context.
#### Example Output
 
<img src="assets/e2sm-rc-trigger.png" alt="Example Output" width="100%">

## 6. Handover Scenario OCUDU

```bash
cd ~/o-ran-testbed-init/Next_Generation_Node_B

./run_handover_scenario.sh
```
### Console Output
```bash 
Running CU and DUs...
# Script: /home/ans93/o-ran-testbed-init/Next_Generation_Node_B/install_scripts/validate_zmq_channel_emulator_config.sh --channel-emulator-only
Successfully validated ZeroMQ channel emulator for UEs: [1 2], Cells: [1 2].
Starting ZeroMQ Channel Emulator...
Expected ZeroMQ Channel Emulator listening ports: 2001 2003 2100 2200
Waiting for ZeroMQ Channel Emulator sockets
Starting CU in background...
ZeroMQ Channel Emulator: RUNNING
gNodeB: RUNNING (cu)
Starting DU 1 in background...
ZeroMQ Channel Emulator: RUNNING
gNodeB: RUNNING (cu du1)
Starting DU 2 in background...
ZeroMQ Channel Emulator: RUNNING
gNodeB: RUNNING (cu du1 du2)
```


### Validate Handover Execution

The script `run_handover_scenario.sh` starts the 5G core, FlexRIC, CU, DUs, and UEs. Once the UEs establish their PDU sessions, `run_interactive_handover.sh` prompts for a handover. Select `1: OCUDU` and enter the current CU UE ID listed for the serving DU. The ID can be `0` and can change after a handover. Use `./run_handover_scenario.sh show` to open the component logs in separate terminals.



```bash
Running User Equipment...
Running UE 1 in background...
Starting User Equipment in background...
User Equipment: RUNNING (ue1)
Running UE 2 in background...
Starting User Equipment in background...
User Equipment: RUNNING (ue1 ue2)
Waiting for UE 1 to establish a PDU session..........
UE 1 has established a PDU session.
Waiting for UE 2 to establish a PDU session
UE 2 has established a PDU session.

Successfully started the handover scenario.

User Equipment (srsRAN_4G): NOT_RUNNING
User Equipment (Duranta): RUNNING (ue1 ue2)

gNodeB (OCUDU): RUNNING (cu du1 du2)
gNodeB (Duranta): NOT_RUNNING

Near-RT RIC (O-RAN SC): NOT_RUNNING
Near-RT RIC (FlexRIC): RUNNING

5G Core (Open5GS): RUNNING (mme sgwc smf amf sgwu upf hss pcrf nrf scp ausf udm pcf nssf bsf udr webui)
Use CU log to determine current UE IDs?
1: OCUDU
2: OpenAirInterface
3: No
Selection: 1
Please enter the current CU UE ID.
Available DUs/cells: 1 2
Enter q at either prompt to exit.

DU 1 UEs: 1
DU 2 UEs: 0

Target UE number (Enter to refresh): 1
Target DU/cell number: 2

Please ensure that cell 2 is strong enough for UE 1 to synchronize while keeping the current serving cell usable.

Press Enter to send the CONTROL handover request...
Successfully requested handover for UE 1 to DU 2.
```
### Observe Handover
Monitor the UE logs for target-cell synchronization, random access activity, and RRC reconfiguration completion. And inspect the CU logs to confirm successful target-side handover execution and source DU UE context release.

#### CU Logs
```bash
178:2026-11-17T20:05:09.969845 [RRC     ] [I] ue=0 c-rnti=0x4601: DCCH UL rrcReconfigurationComplete
183:2026-11-17T20:05:09.970163 [RRC     ] [I] ue=1 c-rnti=0x4601: DCCH UL rrcReconfigurationComplete
219:2026-11-17T20:05:41.657094 [E2SM-RC ] [I] Executing E2SM-RC Handover Request Trigger intra-CU (inter-DU) handover for ue=1 from source_du=0 to target_du=1
229:2026-11-17T20:05:41.674535 [CU-CP   ] [I] ue=2: "Intra CU Handover Target Routine" started...
234:2026-11-17T20:05:42.852233 [RRC     ] [I] ue=2 c-rnti=0x4602: DCCH UL rrcReconfigurationComplete
241:2026-11-17T20:05:42.853105 [CU-CP   ] [I] ue=2: "Intra CU Handover Target Routine" finished successfully
245:2026-11-17T20:05:43.071955 [CU-CP-F1] [I] Rx PDU du=1 ue=1 cu_ue=0 du_ue=0: UEContextReleaseComplete
252:2026-11-17T20:05:47.801844 [E2SM-RC ] [I] Executing E2SM-RC Handover Request Trigger intra-CU (inter-DU) handover for ue=0 from source_du=1 to target_du=0
262:2026-11-17T20:05:47.809493 [CU-CP   ] [I] ue=3: "Intra CU Handover Target Routine" started...
270:2026-11-17T20:05:48.995161 [RRC     ] [I] ue=3 c-rnti=0x4602: DCCH UL rrcReconfigurationComplete
277:2026-11-17T20:05:48.996047 [CU-CP   ] [I] ue=3: "Intra CU Handover Target Routine" finished successfully
281:2026-11-17T20:05:49.200486 [CU-CP-F1] [I] Rx PDU du=2 ue=0 cu_ue=0 du_ue=0: UEContextReleaseComplete

```

#### UE1 Logs
```bash
[NR_MAC] UE 0 RNTI 4601 stats sfn: 0.0, cumulated bad DCI 0
[PHY]    Frame.slot: 50.4: DCI 1 of 1 total DCIs found --> rnti 4601 : format 1
[PHY]    [UE 0] 50.8 ULSCH PDU pdu_bit_map 1 rnti 17921 handle 65536 bwp_size 106 bwp_start 0 subcarrier_spacing 0 cyclic_prefix 0 target_code_rate 9480 qam_mod_order 6 mcs_index 28 mcs_table 0 transform_precoding 1 data_scrambling_id 0 nrOfLayers 1 Tpmi 0 ul_dmrs_symb_pos 2180 dmrs_config_type 0 ul_dmrs_scrambling_id 0 scid 0 num_dmrs_cdm_grps_no_data 2 dmrs_ports 1 resource_alloc 0 rb_start 0 rb_size 6 vrb_to_prb_mapping 0 frequency_hopping 0 tx_direct_current_location 0 uplink_frequency_shift_7p5khz 0 start_symbol_index 0 nr_of_symbols 14 tbslbrm 0 ldpcBaseGraph 1 ulsch_indicator 1 pusch_data->rv_index 0 pusch_data->harq_process_id 0 pusch_data->new_data_indicator 1 pusch_data->num_cb 0
[PHY]    Frame.slot: 51.2: DCI 1 of 1 total DCIs found --> rnti 4601 : format 1
[PHY]    receive harq process: 0x7f6f9c41c970 harqPid=0, rv=0, ndi=1, rntiType=0 new transmission= yes
[PHY]    Frame.slot: 51.3: DCI 1 of 1 total DCIs found --> rnti 4601 : format 1
[PHY]    receive harq process: 0x7f6f9c41c9d8 harqPid=1, rv=0, ndi=1, rntiType=0 new transmission= yes
[NR_MAC] UE 0 RNTI 4601 stats sfn: 128.0, cumulated bad DCI 0
[PHY]    Frame.slot: 139.9: DCI 1 of 1 total DCIs found --> rnti 4601 : format 1
[PHY]    receive harq process: 0x7f6f9c41c9d8 harqPid=1, rv=0, ndi=1, rntiType=0 new transmission= yes
[NR_RRC] [UE 0] RNTI 0x4601 Processing reconfigurationWithSync
[NR_RRC] [UE 0] RNTI 0x4601 updated ARFCN_SSB=368410
[NR_RRC] [UE 0] RNTI 0x4602 Received masterKeyUpdate (nextHopChainingCount 0): update security keys
[NR_RRC] [UE 0] RNTI 0x4602 SIB1 decoded
[NR_RRC] [UE 0] RNTI 0x4602 RRCReconfiguration includes radio Bearer Configuration
[NR_MAC] Received reconfigurationWithSync
[NR_MAC] Configuring CRNTI 4602
[NR_RRC] [UE 0] RNTI 0x4602 State = NR_RRC_CONNECTED
[NR_RRC] [UE 0] RNTI 0x4602 RRCReconfiguration includes Measurement Configuration
[NR_RRC] rrcReconfigurationComplete Encoded 10 bits (2 bytes)
[NR_RRC] [UE 0] RNTI 0x4602  Logical Channel UL-DCCH (SRB1), Generating RRCReconfigurationComplete (bytes 2)
[NR_RRC] [UE 0] RNTI 0x4602 BCCH update: phyCellID 1->0, arfcn_ssb 368410->368410
```

#### UE2 Logs
```bash
[NR_MAC] UE 0 RNTI 4601 stats sfn: 896.0, cumulated bad DCI 0
[PHY]    Frame.slot: 975.9: DCI 1 of 1 total DCIs found --> rnti 4601 : format 1
[PHY]    receive harq process: 0x7f4d37544aa8 harqPid=3, rv=0, ndi=1, rntiType=0 new transmission= yes
[NR_RRC] [UE 0] RNTI 0x4601 Processing reconfigurationWithSync
[NR_RRC] [UE 0] RNTI 0x4601 updated ARFCN_SSB=368410
[NR_RRC] [UE 0] RNTI 0x4602 Received masterKeyUpdate (nextHopChainingCount 0): update security keys
[NR_RRC] [UE 0] RNTI 0x4602 SIB1 decoded
[NR_RRC] [UE 0] RNTI 0x4602 RRCReconfiguration includes radio Bearer Configuration
[NR_RRC] [UE 0] RNTI 0x4602 State = NR_RRC_CONNECTED
[NR_RRC] [UE 0] RNTI 0x4602 RRCReconfiguration includes Measurement Configuration
[NR_RRC] rrcReconfigurationComplete Encoded 10 bits (2 bytes)
[NR_RRC] [UE 0] RNTI 0x4602  Logical Channel UL-DCCH (SRB1), Generating RRCReconfigurationComplete (bytes 2)
[NR_MAC] Received reconfigurationWithSync
[NR_MAC] Configuring CRNTI 4602
[NR_RRC] [UE 0] RNTI 0x4602 BCCH update: phyCellID 0->1, arfcn_ssb 368410->368410
[PHY]    Initial sync successful, PCI: 0
[NR_RRC] [UE 0] RNTI 0x4602 BCCH update: phyCellID 1->0, arfcn_ssb 368410->368410
[PHY]    Frame.slot: 993.7: DCI 1 of 1 total DCIs found --> rnti 39 : format 0
[NR_MAC] [UE 0][RAPROC][RA-RNTI 0039] Got RAPID RAR subPDU
```

The UE logs show the RRC reconfiguration procedure, while the CU logs confirm receipt of the RRC reconfiguration completion message, successful completion of the target-side handover routine, and release of the source DU UE context.


## 7. Troubleshooting
### Failed Handover
If handover is failed check UE logs if it synchronize with target cell. Insufficient received signal strength on the target cell can affect synchronization, random access, and successful delivery of the RRC messages.

Configure the relevant path-loss values to 0 dB to establish a low-attenuation baseline and then trigger the handover.

## 8. Conclusion

This tutorial presents a workflow for investigating UE handover using OCUDU and FlexRIC. It covers cell configuration, E2 connectivity, xApp requests, execution validation, and troubleshooting.

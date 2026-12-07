## OCUDU Next Generation Node B

The Next Generation Node B (gNodeB) is a 5G base station configured with OCUDU [\[1\]][ocudu-gnb], connecting User Equipments (UEs) to the 5G Core Network based on the specifications outlined in 3GPP TS 38.300 [\[2\]][ts3191-3gpp], 3GPP TS 38.401 [\[3\]][ts3219-3gpp], and 3GPP TS 38.413 [\[4\]][ts3223-3gpp].

## Usage

- **Compile**: Use `./full_install.sh` to build and install the gNodeB software.
- **Tests**: Use `./run_tests.sh` to build and run software tests separately from installation.
- **Rebuild**: Use `./rebuild_code.sh` to rebuild and reinstall the gNodeB software after source changes. The script reuses the existing build directory, so unchanged files are not rebuilt.
- **Generate Configurations**: Use `./generate_configurations.sh` to create configuration files.
  - The script automatically retrieves the 5G Core Network's AMF address and the SCTP address from the Near-Real-Time RAN Intelligent Controller's E2 Terminator. If either are not found locally, the script will prompt the user to enter the address manually.
  - An optional list of UE numbers for multi-UE emulation can be provided with `--ues <ue_numbers>` as a comma-separated list, for example `./generate_configurations.sh --ues 1,2,3`, to generate the ZeroMQ channel emulator configuration (see [here](/Next_Generation_Node_B/README.md#simulating-multiple-ues-and-cells-with-a-zeromq-channel-emulator) for more information).
  - Configuration files can be accessed and modified in the `configs` directory.
- **Start the gNodeB**: Use `./run.sh` to start the gNodeB, or `./run_background.sh` to run it as a background process where the output is redirected to `logs/gnb_stdout.txt`.
- **Stop the gNodeB**: Terminate the gNodeB with `./stop.sh`.
- **Status**: Check if the gNodeB is running with `./is_running.sh`.
- **Logs**: Access logs by navigating to the `logs` directory.
- **Uninstall**: Use `./uninstall.sh` to remove the gNodeB software.

> [!TIP]
> If the directory `RAN_Intelligent_Controllers/Near-Real-Time-RIC` is not found, then the `generate_configurations.sh` script will disable the E2 interface. Alternatively, if prompted to enter an E2 address, enter nothing ("") to disable the E2 interface in the gNodeB configuration.

## Simulating Multiple UEs and Cells with a ZeroMQ Channel Emulator

By default, the gNodeB uses a ZeroMQ (ZMQ) channel emulator with cell 1 and UEs 1, 2, and 3. It supports multi-UE and multi-cell emulation. When `USE_NIST_ZMQ_CHANNEL_EMULATOR` is set to `false`, the OCUDU Multi-UE Emulation tutorial broker [\[5][ocudu-multi-ue], [6\]][ocudu-multi-ue-grc] is used instead. The Python runtime script is generated under `zmq_channel_emulator` using `install_scripts/generate_nist_zmq_channel_emulator.sh`. The generator accepts comma-separated UE and cell numbers, such as `--ues 1,2,3 --cells 1,2`.

To connect the gNodeB directly to a single SRS UE without the channel emulator, set all occurrences of `USE_ZMQ_CHANNEL_EMULATOR` to `false`, then run the base directory configuration script: `../generate_configurations.sh`.

<details>
<summary>Disable ZeroMQ channel emulator</summary>

```bash
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=true$/USE_ZMQ_CHANNEL_EMULATOR=false/' ../run.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=true$/USE_ZMQ_CHANNEL_EMULATOR=false/' ../generate_configurations.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=true$/USE_ZMQ_CHANNEL_EMULATOR=false/' run.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=true$/USE_ZMQ_CHANNEL_EMULATOR=false/' generate_configurations.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=true$/USE_ZMQ_CHANNEL_EMULATOR=false/' is_running.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=true$/USE_ZMQ_CHANNEL_EMULATOR=false/' run_background.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=true$/USE_ZMQ_CHANNEL_EMULATOR=false/' stop.sh
```

</details>

To restore the default channel emulator configuration, set all occurrences of `USE_ZMQ_CHANNEL_EMULATOR` to `true`, then run the base directory configuration script: `../generate_configurations.sh`.

<details>
<summary>Enable ZeroMQ channel emulator (default)</summary>

```bash
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' ../run.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' ../generate_configurations.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' run.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' generate_configurations.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' is_running.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' run_background.sh
sed -i 's/^USE_ZMQ_CHANNEL_EMULATOR=false$/USE_ZMQ_CHANNEL_EMULATOR=true/' stop.sh
```

</details>

> [!NOTE]
> When the ZeroMQ channel emulator is enabled, the base directory `run.sh` starts all but the first UE as background processes, then starts the first UE in the foreground.

<details>
<summary>Configure multiple UEs</summary>

To configure a specific emulated UE set, pass the UE numbers to the base directory generator with `--ues` as a comma-separated list, e.g., `../generate_configurations.sh --ues 1,2,3`. The generated channel emulator creates one downlink and one uplink route for each requested UE, and the base directory `run.sh` launches the generated UE set.

</details>

<details>
<summary>Troubleshoot UE attach</summary>

If one or more UEs remain stuck while attaching with the ZeroMQ channel emulator, check `ZMQ_TIMEOUT` in `Next_Generation_Node_B/zmq_channel_emulator/zmq_channel_emulator.py`. Slower systems may require an increase from the default value of `100`, but larger values may slow attach and PDU session establishment. `ZMQ_HIGH_WATER_MARK` is left as `-1` by default to use the GNU Radio/ZeroMQ default buffering behavior.
</details>


<details>
<summary>Configure multiple cells</summary>

To configure multiple cells with the channel emulator, pass `--cells <cell_numbers>` to the base directory generator, e.g., `../generate_configurations.sh --cells 1,2,3`. The generated channel emulator creates one gNB-side downlink/uplink port pair per cell and one path-loss control for each cell/UE pair. Specific UEs can be specified with `--ues <ue_numbers>`, e.g., `--ues 9,8,7`.

For automatic handover, configure at least two cells and run `run_handover_scenario.sh`. The scenario uses the Duranta UE, with each cell running in a separate OCUDU DU connected to one CU. The script enables the Duranta UE, FlexRIC, and ZeroMQ channel emulator, and these settings persist after the scenario exits. If these settings change or required CU E2 or Duranta UE configurations are missing, the script regenerates configurations for the existing UEs and cells.
</details>

<details>
<summary>Retrieve UE connection details</summary>

After UEs are running their C-RNTIs and PDU session IPs can be retrieved with the following. C-RNTIs may not match UE numbers because they are temporary and follow RACH completion order.

```bash
# List C-RNTIs and PDU sessions for all UEs:
User_Equipment/additional_scripts/get_all_pdu_sessions.sh

# List PDU sessions for a specific UE:
User_Equipment/install_scripts/get_pdu_sessions.sh 1
User_Equipment/install_scripts/get_pdu_sessions.sh 2
User_Equipment/install_scripts/get_pdu_sessions.sh 3
```

</details>

<a name="control-the-channel-emulator"></a>
<details>
<summary><b>Control the Channel Emulator</b></summary>

The emulator starts without a GUI. To use the GUI, start it before the other testbed components. Run these commands from `Next_Generation_Node_B`:

```bash
# Start without a GUI
./install_scripts/run_zmq_channel_emulator.sh

# Or start with the GUI
./install_scripts/run_zmq_channel_emulator.sh --gui

# Control the running emulator from another terminal
./additional_scripts/run_interactive_channel_emulator.sh

# Stop the emulator
./install_scripts/stop_zmq_channel_emulator.sh
```

Use `--gui` or `--gui true` to open a window, and `--gui false` to run without one. Stop the emulator before changing startup options.

The NIST emulator listens at `http://127.0.0.1:49161` by default. To listen on a different IPv4 address or TCP port, use `--http-bind ADDRESS` and `--http-port PORT` or set `ZMQ_CHANNEL_EMULATOR_HTTP_BIND` and `ZMQ_CHANNEL_EMULATOR_HTTP_PORT`. Set `ZMQ_CHANNEL_EMULATOR_HTTP_HOST` and `ZMQ_CHANNEL_EMULATOR_HTTP_PORT` to change where the interactive script connects. Bind to a non-localhost address only on a trusted testbed network, or use SSH port forwarding to reach a localhost listener.

| Request | Description | Parameters |
|---------|-------------|------------|
| `GET /state` | View the configuration | None |
| `POST /general` | Change time slowdown | `slow_down_ratio` |
| `POST /cell` | Configure uplink AWGN | Required: `cell`. Set `uplink_awgn_enabled`, `uplink_awgn_snr_db`, or both. |
| `POST /ue` | Configure downlink AWGN | Required: `ue`. Set `downlink_awgn_enabled`, `downlink_awgn_snr_db`, or both. |
| `POST /path` | Configure a cell-to-UE path | Required: `cell` and `ue`. Set one or more of `enabled`, `path_loss_linked`, `downlink_path_loss_db`, and `uplink_path_loss_db`. |
| `POST /scenario` | Load a configuration | Complete scenario JSON for the configured cells and UEs |
| `POST /reset` | Restore generated defaults | `{}` |

```bash
# View configuration
curl -fsS http://127.0.0.1:49161/state

# Set both directions of the path between cell 1 and UE 2 to 15 dB
curl -fsS http://127.0.0.1:49161/path -H 'Content-Type: application/json' -d '{"cell":1,"ue":2,"downlink_path_loss_db":15,"uplink_path_loss_db":15}'

# Disable the path between cell 1 and UE 2
curl -fsS http://127.0.0.1:49161/path -H 'Content-Type: application/json' -d '{"cell":1,"ue":2,"enabled":false}'

# Save and reload a scenario
curl -fsS http://127.0.0.1:49161/state > scenario.json
curl -fsS http://127.0.0.1:49161/scenario -H 'Content-Type: application/json' --data-binary @scenario.json

# Restore generated defaults
curl -fsS http://127.0.0.1:49161/reset -H 'Content-Type: application/json' -d '{}'
```

- Enable/disable settings: `true` or `false`.
- Time slowdown ratio: 1 or greater.
- Path loss: 0 dB or greater.
- Linked path loss: Uplink and downlink values remain equal. If both are specified, they must match. Linking defaults to the current downlink value.
- AWGN: Uplink per cell, downlink per UE after combining cell signals.
- HTTP supports values beyond the GUI slider ranges and precision. Unsupported values are rejected.

</details>

## Duranta UE Interoperability

By default, the testbed uses the srsRAN_4G UE. The Duranta UE can be enabled for testing 5G NR capabilities that require a more complete NR UE implementation, including mobility and handover, operation in bands such as n78, and NR measurements such as SSB-RSRP. The Duranta UE is also used by the multi-cell automatic handover scenario.

Set all occurrences of `USE_DURANTA_UE` to `true` and regenerate the configurations with `../generate_configurations.sh`.

<details>
<summary>Enable Duranta UE</summary>

```bash
sed -i 's/^USE_DURANTA_UE=false$/USE_DURANTA_UE=true/' ../generate_configurations.sh
sed -i 's/^USE_DURANTA_UE=false$/USE_DURANTA_UE=true/' ../run.sh
sed -i 's/^USE_DURANTA_UE=false$/USE_DURANTA_UE=true/' ../full_install.sh
sed -i 's/^USE_DURANTA_UE=false$/USE_DURANTA_UE=true/' install_scripts/validate_zmq_channel_emulator_config.sh
```

</details>

<details>
<summary>Disable Duranta UE (default, using srsRAN_4G UE)</summary>

```bash
sed -i 's/^USE_DURANTA_UE=true$/USE_DURANTA_UE=false/' ../generate_configurations.sh
sed -i 's/^USE_DURANTA_UE=true$/USE_DURANTA_UE=false/' ../run.sh
sed -i 's/^USE_DURANTA_UE=true$/USE_DURANTA_UE=false/' ../full_install.sh
sed -i 's/^USE_DURANTA_UE=true$/USE_DURANTA_UE=false/' install_scripts/validate_zmq_channel_emulator_config.sh
```

</details>

## E2 Interface

By default, the gNodeB's Distributed Unit (DU) connects to the O-RAN Software Community's Near-Real-Time RAN Intelligent Controller (O-RAN SC Near-RT RIC) E2 Terminator. To use FlexRIC instead of O-RAN SC's Near-RT RIC, set all occurrences of `USE_FLEXRIC` to `true`, then run `../generate_configurations.sh`.

To report `L1M.SS-RSRP` from each DU, set `SSB_RSRP_REPORT_ENABLED=true` in `generate_configurations.sh` and regenerate the configurations. Use Duranta UEs for this mode as srsRAN_4G does not support SSB-RSRP CSI reporting. This replaces periodic CQI reports and requires CSI enabled, one active SSB, and one downlink antenna port per cell.

<details>
<summary>Enable FlexRIC</summary>

```bash
sed -i 's/^USE_FLEXRIC=false$/USE_FLEXRIC=true/' ../full_install.sh
sed -i 's/^USE_FLEXRIC=false$/USE_FLEXRIC=true/' ../full_uninstall.sh
sed -i 's/^USE_FLEXRIC=false$/USE_FLEXRIC=true/' ../generate_configurations.sh
sed -i 's/^USE_FLEXRIC=false$/USE_FLEXRIC=true/' ../run.sh
sed -i 's/^USE_FLEXRIC=false$/USE_FLEXRIC=true/' ../stop.sh
sed -i 's/^USE_FLEXRIC=false$/USE_FLEXRIC=true/' generate_configurations.sh
```

</details>

<details>
<summary>Disable FlexRIC (default, using O-RAN SC Near-RT RIC)</summary>

```bash
sed -i 's/^USE_FLEXRIC=true$/USE_FLEXRIC=false/' ../full_install.sh
sed -i 's/^USE_FLEXRIC=true$/USE_FLEXRIC=false/' ../full_uninstall.sh
sed -i 's/^USE_FLEXRIC=true$/USE_FLEXRIC=false/' ../generate_configurations.sh
sed -i 's/^USE_FLEXRIC=true$/USE_FLEXRIC=false/' ../run.sh
sed -i 's/^USE_FLEXRIC=true$/USE_FLEXRIC=false/' ../stop.sh
sed -i 's/^USE_FLEXRIC=true$/USE_FLEXRIC=false/' generate_configurations.sh
```

</details>

## O1 Interface

The gNodeB can also be monitored and controlled through the OCUDU O1 Adapter [\[7\]][ocudu-o1-adapter]. Management scripts for the O1 interface are located in the `additional_scripts/` directory. Use `./additional_scripts/install_o1_adapter.sh` to install and build the required components, `./additional_scripts/run_o1_adapter.sh` to start the O1 services, `./additional_scripts/stop_o1_adapter.sh` to stop them, and `./additional_scripts/uninstall_o1_adapter.sh` to remove them.

When running, the O1 setup starts a NETCONF Docker container `ocudu_netconf` and the OCUDU O1 adapter system process. The NETCONF endpoint is exposed at `127.0.0.1:830`.

Use `./additional_scripts/run_interactive_o1.sh` to interactively retrieve NETCONF configuration and operational data and manage performance measurement jobs.

For deployments with a managed O-RU, use `./additional_scripts/run_interactive_ru_controller.sh` to retrieve configuration and alarms, manage performance measurements, configure fronthaul interfaces, and activate or deactivate carriers over the Open Fronthaul M-plane.

> [!NOTE]
> By default, the NETCONF server uses a bundled configuration profile that may differ from the running gNodeB configuration. A custom NETCONF configuration can be provided through `ocudu_netconf/default_config.xml`.

## OCUDU Grafana WebUI

The gNodeB includes support for visualizing performance metrics via a Grafana dashboard hosted at `http://localhost:3300`.

- **Start Grafana WebUI**: Start the dashboard and its Docker Compose dependencies with `./start_grafana_webui.sh`.
- **Stop Grafana WebUI**: Stop the dashboard container with `./stop_grafana_webui.sh`.

![OCUDU Grafana WebUI and ZeroMQ Channel Emulator](../Images/OCUDU_Grafana_WebUI.png)

## References

1. OCUDU Ecosystem Foundation. [https://ocudu.org][ocudu-gnb]
2. 3GPP TS 38.300: NR; NR and NG-RAN Overall description; Stage-2 [https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3191][ts3191-3gpp]
3. 3GPP TS 38.401: NG-RAN; Architecture description. [https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3219][ts3219-3gpp]
4. 3GPP TS 38.413: NG-RAN; NG Application Protocol (NGAP). [https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3223][ts3223-3gpp]
5. OCUDU Project Documentation: OCUDU with srsUE [https://ocudu.gitlab.io/ocudu_docs/tutorials/srsue/#multi-ue-emulation][ocudu-multi-ue]
6. OCUDU Multi-UE Emulation GRC [https://gitlab.com/ocudu/ocudu_docs/-/blob/main/docs/tutorials/srsue/assets/multi_ue_scenario.grc][ocudu-multi-ue-grc]
7. OCUDU O1 Adapter [https://gitlab.com/ocudu/ocudu_elements/ocudu_oran_apps/ocudu_o1_adapter][ocudu-o1-adapter]

<!-- References -->

[ocudu-gnb]: https://ocudu.org
[ts3191-3gpp]: https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3191
[ts3219-3gpp]: https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3219
[ts3223-3gpp]: https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3223
[ocudu-multi-ue]: https://ocudu.gitlab.io/ocudu_docs/tutorials/srsue/#multi-ue-emulation
[ocudu-multi-ue-grc]: https://gitlab.com/ocudu/ocudu_docs/-/blob/main/docs/tutorials/srsue/assets/multi_ue_scenario.grc
[ocudu-o1-adapter]: https://gitlab.com/ocudu/ocudu_elements/ocudu_oran_apps/ocudu_o1_adapter

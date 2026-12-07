## Flexible RAN Intelligent Controller (FlexRIC)

The Near-RT RIC, conceptualized by the O-RAN Alliance's Working Group 3 (WG3) [\[1\]][oran-wg3] and implemented by EURECOM [\[2][mosaic5g-flexric], [3\]][eurecom-nearrtric], enables dynamic management and optimization of Radio Access Networks (RAN).

## Usage

- **Compile**: Use `./full_install.sh` to build and install the Near-RT RIC software.
- **Generate Configurations**: Use `./generate_configurations.sh` to create configuration files.
  - Configuration files can be accessed and modified in the `configs` directory.
- **Start the Near-RT RIC**: Use `./run.sh` to start the Near-RT RIC application.
- **Stop the Near-RT RIC**: Terminate the Near-RT RIC with `./stop.sh`.
- **Status**: Check if the Near-RT RIC is running with `./is_running.sh`.
- **Logs**: Access logs by navigating to the `logs` directory.
- **Uninstall**: Use `./uninstall.sh` to remove the Near-RT RIC software.

## Running an xApp

Start FlexRIC and connect the E2 nodes before launching an xApp from this directory.

- **KPM Monitor xApp (`xapp_kpm_moni`)**: Run `./run_xapp_kpm_moni.sh` to print E2SM-KPM measurements to the terminal.

  <details>
  <summary>Report styles and measurements</summary>

  The script sets `XAPP_DURATION=-1` to run the xApp indefinitely. The xApp requests a 1000 ms reporting period and supports E2SM-KPM Report Styles 1 through 5, depending on the E2 node. Style 1 reports node or cell measurements. Style 2 requires a known UE ID; Style 5 requires at least two. The Style 4 S-NSSAI filter uses four octets for Slice/Service Type (SST) and Slice Differentiator (SD), or one octet for SST alone when SD is `0xFFFFFF`.

  | UE Measurement | Unit | Description |
  |----------------|------|-------------|
  | `DRB.PdcpSduVolumeDL`, `DRB.PdcpSduVolumeUL` | Mb | Downlink and uplink PDCP SDU volume since the previous report |
  | `DRB.RlcSduDelayDl` | μs | Downlink RLC buffering delay, averaged over 100 ms in Duranta |
  | `DRB.UEThpDl`, `DRB.UEThpUl` | kbps | Downlink and uplink UE throughput |
  | `RRU.PrbTotDl`, `RRU.PrbTotUl` | % | Downlink and uplink physical resource block utilization |

  Cell measurements include `CARR.PDSCHMCSDist` and `CARR.PUSCHMCSDist` (scheduled resource block counts), `L1M.SS-RSRP` (dBm), `MR.NRScSSSINR` (dB), and `RRC.ConnMean` (mean number of RRC connections). Duranta's `CARR.PDSCHMCSDist.BinX.BinY.BinZ` counts PDSCH resource blocks scheduled for UEs, excluding broadcast resources [\[4\]][ts28552-3gpp], [\[5\]][ts38214-3gpp]:

  - `BinX`: rank (1-8)
  - `BinY`: PDSCH MCS table index (1-3)
  - `BinZ`: MCS index (0-31)

  Available measurements depend on the E2 node and its configuration. An OCUDU DU can report `RRU.PrbTotDl` and `RRU.PrbTotUl` both per UE and per node. See the sample [UE](additional_scripts/sample_KPI_Metrics.csv) and [cell](additional_scripts/sample_KPI_Metrics_Cells.csv) CSV files for more examples.

  </details>
  <hr>

- **KPM Monitor to CSV xApp**: Run `./additional_scripts/run_xapp_kpm_moni_write_to_csv.sh`.

  <details>
  <summary>CSV output and Grafana</summary>

  Writes UE reports to `logs/KPI_Metrics.csv` and cell reports to `logs/KPI_Metrics_Cells.csv`. The first argument is the reporting period in milliseconds (default: `1000`). The script sets `XAPP_DURATION=-1` to run the xApp indefinitely. See [Grafana setup](#kpm-monitor-visualization-in-grafana).

  </details>
  <hr>

- **KPM Monitor to InfluxDB v2 xApp**: Run `./additional_scripts/run_xapp_kpm_moni_write_to_influxdb.sh`.

  <details>
  <summary>InfluxDB output</summary>

  Writes UE and cell reports as `kpm_measurements` and `kpm_cell_measurements` to the `xapp-kpm-moni` bucket at `http://localhost:8086`. The script starts InfluxDB if needed and loads its token. The first argument is the reporting period in milliseconds (default: `1000`). The script sets `XAPP_DURATION=-1` to run the xApp indefinitely. The xApp clears the bucket at startup by default.

  </details>
  <hr>

- **MAC + RLC + PDCP + GTP Monitor xApp (`xapp_gtp_mac_rlc_pdcp_moni`)**: Run `./additional_scripts/run_xapp_gtp_mac_rlc_pdcp_moni.sh`.

  <details>
  <summary>Layer-specific measurements</summary>

  Prints indication latency for the FlexRIC MAC, RLC, PDCP, and GTP service models. In a split Duranta gNodeB, the DU provides MAC and RLC reports, and the CU provides PDCP and GTP reports. The script sets `XAPP_DURATION=-1` to run the xApp indefinitely.

  </details>
  <hr>

- **RIC Control xApp (`xapp_kpm_rc`)**: Run `./additional_scripts/run_xapp_kpm_rc.sh`.

  <details>
  <summary>Radio bearer control</summary>

  Uses a UE ID from a KPM report to configure QoS flow mapping on a data radio bearer through E2SM-RC Control Style 1 (Radio Bearer Control). Run it with an attached UE and an E2 node that supports this action. The script sets `XAPP_DURATION=-1` to run the xApp indefinitely. Use the KPM Monitor to collect measurements without sending control requests.

  </details>
  <hr>

- **RIC Control Monitor xApp (`xapp_rc_moni`)**: Run `./additional_scripts/run_xapp_rc_moni.sh`.

  <details>
  <summary>RAN control reports</summary>

  Uses E2SM-RC Report Style 1 (Message Copy) and Style 4 (UE Information) when the E2 node supports them. It prints selected RRC messages, UE IDs, and RRC state changes without sending control requests. The script sets `XAPP_DURATION=-1` to run the xApp indefinitely.

  </details>
  <hr>

- **Handover Trigger xApp (`xapp_handover_trigger`)**: Run `./additional_scripts/run_xapp_handover_trigger.sh`. In a second terminal, run `./additional_scripts/run_interactive_handover.sh` to select the CU implementation, UE, and destination DU.

  <details>
  <summary>Handover control and HTTP requests</summary>

  The split Duranta (OpenAirInterface) and OCUDU scenarios use E2SM-RC Control Style 3 (Connected Mode Mobility Control), Action 1 (Handover Control). Connect the CU to FlexRIC with E2SM-RC enabled, start both DUs, and attach the UE.

  The interactive script supports both Duranta and OCUDU. It lists connected UEs and fills in the request for the selected UE and target cell.

  Applications on the same host can POST JSON to `127.0.0.1:49160`. For Duranta:

  ```bash
  curl -X POST http://localhost:49160 -H 'Content-Type: application/json' -d '{"ue_id":1,"target_cell":11111112}'
  ```

  Replace both numbers with values from the running deployment. `ue_id` is the current Duranta CU UE ID, not the IMSI or C-RNTI. `target_cell` is the decimal NR Cell Identity (NCI), not the physical cell ID or DU number. Direct requests for OCUDU require the full UE identity and AMF information, which the interactive script supplies.

  A successful HTTP response indicates that the request was accepted. Check the CU and UE logs to verify the handover, as shown in the UE handover tutorial [\[6\]][handover-tutorial].

  </details>

## KPM Monitor Visualization in Grafana

The CSV xApp saves E2SM-KPM reports in `logs/`. The Python server at `additional_scripts/python_server_for_grafana.py` makes the CSV files available on `http://localhost:3030/` for the Grafana [\[7\]][grafanalabs-grafana] dashboard.

- **Real-Time Metrics**: To start the xApp that generates `logs/KPI_Metrics.csv`, the Python server that hosts the file, and the Grafana server, run the following.
  ```console
  ./additional_scripts/start_grafana_with_xapp_kpm_moni.sh
  ```

- **Historical Metrics**: Since it is not a requirement for the xApp to actively write metrics to `logs/KPI_Metrics.csv`, the Python server and Grafana server can be started without the xApp by running the following.
  ```console
  ./additional_scripts/start_grafana_only.sh
  ```
  A sample KPI_Metrics.csv file has been provided, and can be applied with `cp additional_scripts/sample_KPI_Metrics.csv logs/KPI_Metrics.csv`.

- **Initial Configuration**: The dashboard uses the Infinity plugin (yesoreyeram-infinity-datasource [\[8\]][grafana-infinity]), which will require creating a data source under Connections → Data sources → Add data source → Infinity. Configure it under URL, Headers & Params → Base URL → Type "`http://localhost:3030/`" → Save & test.

- **Stop Grafana**: To stop the Grafana server, Python server, and xApp, use `./additional_scripts/stop_grafana_and_python_server.sh`.

The Grafana dashboard is accessible at `http://localhost:3000` with default credentials being "admin". Upon initial startup, import the following JSON file into the Grafana client by navigating to Dashboards → New → Import: `additional_scripts/grafana_xapp_dashboard.json`. Please note that the dashboard and the metrics provided with this software are still in development and therefore may display some inaccurate values. Below is a snapshot of the dashboard in its current state.

<p align="center">
  <img src="../../../Images/xApp_Dashboard.png" alt="Grafana dashboard of xApp KPM metrics" width="75%">
</p>

### Customizing the Service Model Path

This testbed configures the FlexRIC Service Model (SM) shared libraries (`.so` files) to install into `flexric/build/flexric_libraries/lib/flexric/` rather than the default `/usr/local/lib/flexric/`. This can be configured by modifying the `FLEXRIC_LIBRARY_DIR` variable across the scripts prior to installing the Duranta gNodeB and FlexRIC.

## References

1. Working Group 3: Near-Real-time RAN Intelligent Controller and E2 Interface Workgroup. O-RAN Alliance. [https://public.o-ran.org/display/WG3/Introduction][oran-wg3]
2. FlexRIC: an SDK for next-generation SD-RANs. R. Schmidt, M. Irazabal, N. Nikaein. [https://dl.acm.org/doi/10.1145/3485983.3494870][mosaic5g-flexric]
3. Flexible RAN Intelligent Controller (FlexRIC) and E2 Agent. Duranta. [https://github.com/duranta-project/flexric][eurecom-nearrtric]
4. 3GPP TS 28.552: 5G; Management and orchestration; 5G performance measurements. [https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3413][ts28552-3gpp]
5. 3GPP TS 38.214: 5G; NR; Physical layer procedures for data. [https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3216][ts38214-3gpp]
6. UE handover tutorial. [Tutorials/Handover_Scenario_OCUDU.md][handover-tutorial]
7. The open-source platform for monitoring and observability. Grafana Labs. [https://github.com/grafana/grafana][grafanalabs-grafana]
8. Grafana Infinity Datasource. yesoreyeram. [https://github.com/grafana/grafana-infinity-datasource][grafana-infinity]

<!-- References -->

[oran-wg3]: https://public.o-ran.org/display/WG3/Introduction
[mosaic5g-flexric]: https://dl.acm.org/doi/10.1145/3485983.3494870
[eurecom-nearrtric]: https://github.com/duranta-project/flexric
[ts28552-3gpp]: https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3413
[ts38214-3gpp]: https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=3216
[handover-tutorial]: ../../../Tutorials/Handover_Scenario_OCUDU.md
[grafanalabs-grafana]: https://github.com/grafana/grafana
[grafana-infinity]: https://github.com/grafana/grafana-infinity-datasource

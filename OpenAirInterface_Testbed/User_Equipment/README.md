## Duranta User Equipment

The following scripts operationalize a 5G User Equipment (UE) configured with Duranta [\[1\]][duranta-ue], designed to connect to the gNodeB and establish a PDU session with the 5G Core Network based on the specifications outlined in 3GPP TS 36.300 [\[2\]][ts2430-3gpp], 3GPP TS 36.331 [\[3\]][ts2440-3gpp], 3GPP TS 36.401 [\[4\]][ts2442-3gpp], 3GPP TS 36.413 [\[5\]][ts2446-3gpp], and 3GPP TS 23.401 [\[6\]][ts849-3gpp].

## Usage

- **Compile**: Use `./full_install.sh` to build and install the UE software.
- **Tests**: Use `./run_tests.sh` to build and run UE and gNodeB tests separately from installation.
- **Generate Configurations**: Use `./generate_configurations.sh` to create configuration files.
  - Configuration files can be accessed and modified in the `configs` directory.
- **Start the UE**: Use `./run.sh` to start the UE, or `./run_background.sh` to run it as a background process where the output is redirected to `logs/ue1_stdout.txt`.
  - To operate multiple UEs, execute `./run.sh <N>` or `./run_background.sh <N>`, where `<N>` is an identifying number for the UE. If the subscriber information for `<N>` is not registered with the 5G Core, the script will automatically generate and register the subscriber information before starting the UE.
- **Stop the UE**: Terminate the UE with `./stop.sh`.
  - To stop an individual UE, use `./stop.sh <N>`.
- **Status**: Check running UEs with `./is_running.sh`. The output will display which UEs are running.
- **Logs**: Access logs by navigating to the `logs` directory.
- **Uninstall**: Use `./uninstall.sh` to remove the UE/gNodeB software.

## Multiple UEs

The `run.sh`, `run_background.sh`, and `stop.sh` scripts can be given an optional `<N>` argument (default: 1) to specify which UE to run or stop. Each UE is assigned the following unique parameters:

- IMEI
- IMSI
- Key
- Network namespace

To customize the SIM subscriber information or to get more information about how they are generated, refer to the `ue_credentials_generator.sh` script. For UE 1, UE 2, and UE 3, the SIM subscriber information is pre-registered with the 5G Core Network. For `<N>` values greater than 3, the unique values are generated dynamically, registered with the 5G Core, and stored in the `configs` directory as their own `ue<N>.conf` file before starting the UE software.

## Supported Radio Devices

The UE software supports multiple radio configurations, including the RF Simulator (`SIMU`), ZeroMQ (`ZMQ`), and Universal Software Radio Peripheral (`USRP`). To specify the desired radio device, set the `RADIO_TYPE` variable at the beginning of both the `full_install.sh` and `generate_configurations.sh` scripts prior to compiling and installing the software.

**Note:** ZMQ supports one gNodeB and one UE by default. Enable the ZeroMQ channel emulator [\[7\]][zeromq-duranta] to support multiple UEs and/or cells.

## ImScope

ImScope can be built for the UE by setting `USE_IMSCOPE=true` in `full_install.sh` before running it. Runtime ImScope is disabled by default. Set `USE_UE_IMSCOPE=true` in `../run.sh`, or pass `--ue-imscope` to `../run.sh`, to enable UE ImScope at runtime. The "Save IQ" button saves captured I/Q data to CSV files in `openairinterface5g/cmake_targets/ran_build/build/`. For more information, see the Duranta documentation [[8]][duranta-imscope].

<details>
<summary>Enable ImScope</summary>
<hr>

```bash
sed -i 's/^USE_IMSCOPE=.*$/USE_IMSCOPE=true/' full_install.sh
sed -i 's/^USE_UE_IMSCOPE=.*$/USE_UE_IMSCOPE=true/' ../run.sh
sed -i 's/^USE_IMSCOPE=.*$/USE_IMSCOPE=true/' run.sh
sed -i 's/^USE_IMSCOPE=.*$/USE_IMSCOPE=true/' run_gdb.sh
```

</details>

<details>
<summary>Disable ImScope (default)</summary>
<hr>

```bash
sed -i 's/^USE_IMSCOPE=.*$/USE_IMSCOPE=false/' full_install.sh
sed -i 's/^USE_UE_IMSCOPE=.*$/USE_UE_IMSCOPE=false/' ../run.sh
sed -i 's/^USE_IMSCOPE=.*$/USE_IMSCOPE=false/' run.sh
sed -i 's/^USE_IMSCOPE=.*$/USE_IMSCOPE=false/' run_gdb.sh
```

</details>

For gNodeB ImScope, see the Next Generation Node B README [\[9\]][gh-gnb-imscope].

## RF Simulator Server

By default, the RF simulator server is set to the gNodeB host. To make the UE the server, add `--rfsim-server` to the `run.sh` command. This is useful in multi-DU scenarios where the UE may be handed over between different DUs.

## Interacting with the UE

- **Simulate UE traffic to Core**:
  `./additional_scripts/simulate_ue_traffic_to_core.sh <UE_NUMBER> [BANDWIDTH] [DURATION]`
  - Sends traffic from the UE to the core. Default bandwidth: 1M, duration: 60s.

- **Simulate Core traffic to UE**:
  `./additional_scripts/simulate_core_traffic_to_ue.sh <UE_NUMBER> [BANDWIDTH] [DURATION]`
  - Sends traffic from the core to the UE. Default bandwidth: 1M, duration: 60s.

- **Open UE shell**:
  `./additional_scripts/open_ue_shell.sh <UE_NUMBER>`
  - Opens a shell in the UE's network namespace.

## References

1. Duranta - An open, research-grade RAN + UE reference stack. LF Networking. [https://lfnetworking.org/projects/duranta][duranta-ue]
2. 3GPP TS 36.300: Evolved Universal Terrestrial Radio Access (E-UTRA) and Evolved Universal Terrestrial Radio Access Network (E-UTRAN); Overall description; Stage 2. [https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=2430][ts2430-3gpp]
3. 3GPP TS 36.331: Evolved Universal Terrestrial Radio Access (E-UTRA); Radio Resource Control (RRC); Protocol specification. [https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=2440][ts2440-3gpp]
4. 3GPP TS 36.401: Evolved Universal Terrestrial Radio Access Network (E-UTRAN); Architecture description. [https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=2442][ts2442-3gpp]
5. 3GPP TS 36.413: Evolved Universal Terrestrial Radio Access Network (E-UTRAN); S1 Application Protocol (S1AP). [https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=2446][ts2446-3gpp]
6. 3GPP TS 23.401: General Packet Radio Service (GPRS) enhancements for Evolved Universal Terrestrial Radio Access Network (E-UTRAN) access. [https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=849][ts849-3gpp]
7. ZeroMQ. Duranta. [https://github.com/duranta-project/openairinterface5g/blob/develop/radio/zmq/README.md][zeromq-duranta]
8. ImScope. Duranta. [https://github.com/duranta-project/openairinterface5g/blob/develop/openair1/PHY/TOOLS/readme.md?ref_type=heads#imscope][duranta-imscope]
9. Duranta Next Generation Node B. [README.md][gh-gnb-imscope]

<!-- References -->

[duranta-ue]: https://lfnetworking.org/projects/duranta
[ts2430-3gpp]: https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=2430
[ts2440-3gpp]: https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=2440
[ts2442-3gpp]: https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=2442
[ts2446-3gpp]: https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=2446
[ts849-3gpp]: https://portal.3gpp.org/desktopmodules/Specifications/SpecificationDetails.aspx?specificationId=849
[zeromq-duranta]: https://github.com/duranta-project/openairinterface5g/blob/develop/radio/zmq/README.md
[duranta-imscope]: https://github.com/duranta-project/openairinterface5g/blob/develop/openair1/PHY/TOOLS/readme.md?ref_type=heads#imscope
[gh-gnb-imscope]: ../Next_Generation_Node_B/README.md#imscope

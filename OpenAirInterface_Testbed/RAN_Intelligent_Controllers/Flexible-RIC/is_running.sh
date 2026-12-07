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

APTVARS="NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive"
if ! command -v realpath &>/dev/null; then
    echo "Package \"coreutils\" not found, installing..."
    sudo env $APTVARS apt-get install -y coreutils
fi

SCRIPT_DIR=$(dirname "$(realpath "$0")")
cd "$SCRIPT_DIR"

if pgrep -x "nearRT-RIC" >/dev/null; then
    echo "FlexRIC: RUNNING"
else
    echo "FlexRIC: NOT_RUNNING"
fi

if systemctl is-active grafana-server &>/dev/null; then
    if pgrep -f "[p]ython_server_for_grafana.py" >/dev/null; then
        echo "Grafana: RUNNING (with HTTP server)"
    else
        echo "Grafana: RUNNING"
    fi
else
    if pgrep -f "[p]ython_server_for_grafana.py" >/dev/null; then
        echo "Grafana: NOT_RUNNING (with HTTP server)"
    fi
fi

if pgrep -f "[x]app_kpm_moni_write_to_csv" >/dev/null; then
    echo "xApp KPM Moni (CSV): RUNNING"
fi

if pgrep -f "[x]app_kpm_moni " >/dev/null; then
    echo "xApp KPM Moni: RUNNING"
fi

if pgrep -f "[x]app_rc_moni" >/dev/null; then
    echo "xApp RC Moni: RUNNING"
fi

if pgrep -f "[x]app_kpm_rc" >/dev/null; then
    echo "xApp KPM RC: RUNNING"
fi

if pgrep -f "[x]app_gtp_mac_rlc_pdcp_moni" >/dev/null; then
    echo "xApp GTP MAC RLC PDCP Moni: RUNNING"
fi

if pgrep -f "[x]app_handover_trigger" >/dev/null; then
    echo "xApp Handover Trigger: RUNNING"
fi

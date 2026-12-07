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

if pgrep -f "[x]app_handover_trigger" >/dev/null; then
    echo "Stopping xApp Handover Trigger..."
    pkill -f -9 "[x]app_handover_trigger"
fi

if pgrep -f "[x]app_kpm_moni_write_to_csv" >/dev/null; then
    echo "Stopping xApp KPM Moni (CSV)..."
    pkill -9 -f "[x]app_kpm_moni_write_to_csv"
fi

if pgrep -f "[x]app_kpm_moni " >/dev/null; then
    echo "Stopping xApp KPM Moni..."
    pkill -9 -f "[x]app_kpm_moni"
fi

if pgrep -f "[x]app_rc_moni" >/dev/null; then
    echo "Stopping xApp RC Moni..."
    pkill -9 -f "[x]app_rc_moni"
fi

if pgrep -f "[x]app_kpm_rc" >/dev/null; then
    echo "Stopping xApp KPM RC..."
    pkill -9 -f "[x]app_kpm_rc"
fi

if pgrep -f "[x]app_gtp_mac_rlc_pdcp_moni" >/dev/null; then
    echo "Stopping xApp GTP MAC RLC PDCP Moni..."
    pkill -9 -f "[x]app_gtp_mac_rlc_pdcp_moni"
fi

# Clean up leftover database files
rm -f /tmp/xapp_db1 /tmp/xapp_db1-shm /tmp/xapp_db1-wal

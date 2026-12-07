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

# Exit immediately if a command fails
set -e

SCRIPT_DIR=$(dirname "$(realpath "$0")")
PARENT_DIR=$(dirname "$SCRIPT_DIR")
PYTHON="$PARENT_DIR/ocudu_o1_adapter/venv/bin/python3"
CREDENTIALS_FILE="$PARENT_DIR/netconf_credentials.json"

if [ ! -x "$PYTHON" ]; then
    echo "ERROR: Please install the OCUDU O1 adapter first." >&2
    exit 1
fi
if [ ! -r "$CREDENTIALS_FILE" ]; then
    echo "ERROR: Cannot read $CREDENTIALS_FILE. Please start the O1 adapter first." >&2
    exit 1
fi

# Keep stdin available for the menu
exec "$PYTHON" /dev/fd/3 "$CREDENTIALS_FILE" 3<<'PY'
import json
import sys
from pathlib import Path

from lxml import etree
from ncclient import NCClientError, manager
from ncclient.operations import RPCError

NC = "urn:ietf:params:xml:ns:netconf:base:1.0"
NS = {
    "me": "urn:3gpp:sa5:_3gpp-common-managed-element",
    "mon": "urn:ietf:params:xml:ns:yang:ietf-netconf-monitoring",
}
FUNCTIONS = {"du": "GNBDUFunction", "cp": "GNBCUCPFunction", "up": "GNBCUUPFunction"}
for prefix, name in {**FUNCTIONS, "cell": "NRCellDU"}.items():
    NS[prefix] = "urn:3gpp:sa5:_3gpp-nr-nrm-" + name.lower()

CELL = "/me:ManagedElement/du:GNBDUFunction/cell:NRCellDU"
JOBS = " | ".join(
    f"/me:ManagedElement/{p}:{name}/{p}:PerfMetricJob" for p, name in FUNCTIONS.items()
)


def query(path):
    return ("xpath", (NS, path))


def cells(session, operational):
    fields = (
        ("operationalState", "cellState")
        if operational
        else ("nRPCI", "arfcnDL", "bSChannelBwDL")
    )
    path = " | ".join(f"{CELL}/cell:attributes/cell:{name}" for name in fields)
    if operational:
        path += " | /mon:netconf-state/mon:sessions/mon:session/mon:session-id"
        data = session.get(query(path)).data_ele
        print("NETCONF sessions:", len(data.findall(".//mon:session", NS)))
    else:
        data = session.get_config("running", query(path)).data_ele
        print("Configured DU cells in the NETCONF running datastore:")
        print(
            "NOTE: The NETCONF configuration may differ from the running gNodeB configuration."
        )
    rows = data.findall(".//cell:NRCellDU", NS)
    for row in rows:
        values = [
            f"{name}={value}"
            for name in fields
            if (value := row.findtext(f"cell:attributes/cell:{name}", namespaces=NS))
            is not None
        ]
        print(
            f"DU {row.getparent().findtext('{*}id')}, cell {row.findtext('cell:id', namespaces=NS)}:",
            ", ".join(values),
        )
    if not rows:
        print(
            "No operational cell state reported."
            if operational
            else "No configured DU cells returned."
        )


def pm_jobs(session, change):
    jobs = session.get_config("running", query(JOBS)).data_ele.findall(
        ".//{*}PerfMetricJob"
    )
    if not jobs:
        print("No PM jobs configured.")
        return
    for number, job in enumerate(jobs, 1):
        node = job.getparent()
        metrics = ", ".join(
            item.text for item in job.findall("{*}attributes/{*}performanceMetrics")
        )
        print(
            f"{number}: {etree.QName(node).localname} {node.findtext('{*}id')}, job {job.findtext('{*}id')}: "
            f"{job.findtext('{*}attributes/{*}administrativeState')} ({metrics})"
        )
    if not change:
        return
    number = input("Job number (Enter to cancel): ").strip()
    if not number:
        return
    if number not in map(str, range(1, len(jobs) + 1)):
        print("ERROR: Please select a listed job.")
        return
    job = jobs[int(number) - 1]
    job_id = job.findtext("{*}id")
    if sum(item.findtext("{*}id") == job_id for item in jobs) != 1:
        print("ERROR: The adapter uses the same job ID for more than one function.")
        return
    state = job.findtext("{*}attributes/{*}administrativeState")
    if state not in ("LOCKED", "UNLOCKED"):
        print("ERROR: The job does not report a supported administrative state.")
        return
    action, value = (
        ("Enable", "UNLOCKED") if state == "LOCKED" else ("Disable", "LOCKED")
    )
    if input(
        f"{action} performance measurement job {job_id}? [y/N] "
    ).strip().lower() not in ("y", "yes"):
        return
    config = etree.Element(f"{{{NC}}}config")
    parent = config
    for source in (job.getparent().getparent(), job.getparent(), job):
        parent = etree.SubElement(parent, source.tag)
        key = source.find("{*}id")
        etree.SubElement(parent, key.tag).text = key.text
    ns = etree.QName(job).namespace
    attrs = etree.SubElement(parent, f"{{{ns}}}attributes")
    leaf = etree.SubElement(attrs, f"{{{ns}}}administrativeState")
    leaf.set(f"{{{NC}}}operation", "replace")
    leaf.text = value
    session.edit_config(target="running", config=config, default_operation="none")
    print(
        f"Successfully set the administrative state of performance measurement job {job_id} to {value}."
    )


try:
    credentials = json.loads(Path(sys.argv[1]).read_text())
    with manager.connect(
        host="127.0.0.1",
        port=830,
        username=credentials["username"],
        password=credentials["password"],
        hostkey_verify=False,
        allow_agent=False,
        look_for_keys=False,
        timeout=8,
    ) as session:
        while True:
            print("\nOCUDU O1 Management")
            print("1: Get configured DU cells")
            print("2: Get NETCONF sessions and operational cell state")
            print("3: List performance measurement jobs")
            print("4: Enable or disable a performance measurement job")
            print("5: Exit")
            choice = input("Selection: ").strip()
            try:
                if choice in ("1", "2"):
                    cells(session, choice == "2")
                elif choice in ("3", "4"):
                    pm_jobs(session, choice == "4")
                elif choice == "5":
                    break
                else:
                    print("ERROR: Please select 1, 2, 3, 4, or 5.")
            except RPCError as error:
                print(f"ERROR: {error.message}", file=sys.stderr)
except (EOFError, KeyboardInterrupt):
    print()
except (NCClientError, OSError, ValueError, KeyError) as error:
    sys.exit(f"ERROR: {error}")
PY

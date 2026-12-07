#!/usr/bin/env python3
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

import argparse
import json
import re
import subprocess
import urllib.error
import urllib.request
from pathlib import Path


def _yaml_value(path, expression):
    result = subprocess.run(
        ["yq", "eval", expression, str(path)],
        check=True,
        capture_output=True,
        text=True,
    )
    value = result.stdout.strip()
    return None if value in {"", "null"} else value


def resolve_ocudu_ue_identity(ue_id, cu_log, target_du_id=None):
    ue_field = re.compile(rf"\bue={ue_id}\b")
    du_index = None
    serving_du_id = None
    identity = {}
    with Path(cu_log).open(errors="replace") as log:
        for line in log:
            if (
                "==== CU started ===" in line or "CU-CP stopped successfully" in line
                or (du_index is not None and line.rstrip().endswith(f"Removed DU {du_index}"))
                or ("[NGAP" in line and line.rstrip().endswith(f"Updated UE index from ue_index={ue_id}"))
            ):
                du_index = None
                identity.clear()
                continue
            if not ue_field.search(line):
                continue
            created = re.search(r"\bdu_index=(\d+): Created new CU-CP UE\b", line)
            if created:
                du_index = int(created[1])
                serving_du_id = None
                identity.clear()
            elif '"UE Removal Routine" finished successfully' in line or (
                "[CU-CP-F1]" in line and line.rstrip().endswith((": UEContextReleaseCommand", ": UEContextReleaseComplete"))
            ):
                du_index = None
                identity.clear()
            elif du_index is not None and "[CU-CP-F1]" in line:
                du = re.search(r"\bdu=(\d+)\s+ue=", line)
                if du:
                    serving_du_id = int(du[1])
                f1 = re.search(r"\bcu_ue=(\d+)\b", line)
                if f1:
                    identity["gnb_cu_ue_f1ap_id"] = int(f1[1])
            elif du_index is not None and "[NGAP" in line:
                ngap = re.search(r"\bran_ue=(\d+) amf_ue=(\d+)\b", line)
                if ngap:
                    identity["ran_ue_id"] = int(ngap[1])
                    identity["amf_ue_ngap_id"] = int(ngap[2])

    if du_index is None:
        raise RuntimeError(f"No current OCUDU CU context for UE {ue_id} in {cu_log}")
    if target_du_id is not None and target_du_id == serving_du_id:
        raise RuntimeError(f"OCUDU UE {ue_id} is already on DU {target_du_id}")
    if "gnb_cu_ue_f1ap_id" not in identity:
        raise RuntimeError(f"CU log has no F1AP ID for OCUDU UE {ue_id}")
    if "amf_ue_ngap_id" not in identity:
        raise RuntimeError(f"CU log has no NGAP identity for the current OCUDU UE {ue_id}")
    return {"ue_id": ue_id, **identity}


def _ocudu_target_cell(config_path):
    gnb_id = int(_yaml_value(config_path, ".gnb_id"))
    gnb_id_bit_length = int(_yaml_value(config_path, ".gnb_id_bit_length"))
    sector_id = int(_yaml_value(config_path, ".cell_cfg.sector_id"))
    if not 22 <= gnb_id_bit_length <= 32:
        raise RuntimeError(f"Invalid gNB ID bit length in {config_path}: {gnb_id_bit_length}")
    if not 0 <= gnb_id < 1 << gnb_id_bit_length:
        raise RuntimeError(f"gNB ID does not fit its configured bit length in {config_path}")
    sector_id_bit_length = 36 - gnb_id_bit_length
    if not 0 <= sector_id < 1 << sector_id_bit_length:
        raise RuntimeError(f"Sector ID does not fit the NR cell identity in {config_path}")
    target_cell = (gnb_id << sector_id_bit_length) | sector_id

    cu_config_path = config_path.with_name("split_cu.yaml")
    if not cu_config_path.is_file():
        raise RuntimeError(f"CU configuration was not found: {cu_config_path}")
    if int(_yaml_value(cu_config_path, ".gnb_id")) != gnb_id or int(
        _yaml_value(cu_config_path, ".gnb_id_bit_length")
    ) != gnb_id_bit_length:
        raise RuntimeError(f"CU and DU gNB identifiers do not match: {config_path}")
    mobility_cells = _yaml_value(cu_config_path, ".cu_cp.mobility.cells[].nr_cell_id")
    mobility_cell_ids = {int(value) for value in mobility_cells.splitlines()} if mobility_cells else set()
    if target_cell not in mobility_cell_ids:
        raise RuntimeError(f"NR cell ID {target_cell} was not found in {cu_config_path}")
    return target_cell


def resolve_target_cell(ran_type, target_du, du_config_dir):
    extension = "conf" if ran_type == "oai" else "yaml"
    config_path = Path(du_config_dir) / f"split_du{target_du}.{extension}"
    if not config_path.is_file():
        raise RuntimeError(f"DU {target_du} configuration was not found: {config_path}")
    if ran_type == "ocudu":
        return _ocudu_target_cell(config_path)
    match = re.search(r"(?m)^\s*nr_cellid\s*=\s*(\d+)L?\s*;", config_path.read_text(errors="replace"))
    if match is None:
        raise RuntimeError(f"NR cell ID was not found in {config_path}")
    return int(match.group(1))


def _ocudu_guami(amf_config):
    amf_text = Path(amf_config).read_text()
    mnc_match = re.search(r"(?m)^\s*mnc:\s*([0-9]+)\s*$", amf_text)
    if mnc_match is None:
        raise RuntimeError("MNC is missing from the AMF configuration")
    return {
        "mcc": int(_yaml_value(amf_config, ".amf.guami[0].plmn_id.mcc")),
        "mnc": int(mnc_match.group(1)),
        "mnc_digit_len": len(mnc_match.group(1)),
        "amf_region_id": int(_yaml_value(amf_config, ".amf.guami[0].amf_id.region")),
        "amf_set_id": int(_yaml_value(amf_config, ".amf.guami[0].amf_id.set")),
        "amf_pointer": int(_yaml_value(amf_config, ".amf.guami[0].amf_id.pointer") or 0),
    }


def build_handover_request(ran_type, ue_id, target_du, du_config_dir, cu_log=None, amf_config=None):
    target_cell = resolve_target_cell(ran_type, target_du, du_config_dir)
    if ran_type == "oai":
        if not 0 < ue_id <= 0xFFFFFFFF:
            raise ValueError("OAI CU UE ID must be a positive 32-bit integer")
        return {"ue_id": ue_id, "target_cell": target_cell}
    if ue_id < 0:
        raise ValueError("OCUDU CU UE ID must be nonnegative")
    if cu_log is None or amf_config is None:
        raise RuntimeError("--cu-log and --amf-config are required for OCUDU")
    target_du_id = _yaml_value(Path(du_config_dir) / f"split_du{target_du}.yaml", ".gnb_du_id")
    identity = resolve_ocudu_ue_identity(ue_id, cu_log, int(target_du_id) if target_du_id is not None else None)
    identity.update(_ocudu_guami(amf_config))
    identity["target_cell"] = target_cell
    return identity


def send_handover_request(request, url="http://127.0.0.1:49160", timeout=65):
    encoded = json.dumps(request, separators=(",", ":")).encode()
    http_request = urllib.request.Request(url, data=encoded, headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(http_request, timeout=timeout) as response:
            return response.read().decode()
    except urllib.error.HTTPError as error:
        body = error.read().decode(errors="replace")
        raise RuntimeError(f"Handover xApp returned HTTP {error.code}: {body}") from error
    except urllib.error.URLError as error:
        raise RuntimeError(f"Could not reach the handover xApp at {url}: {error.reason}") from error


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--ran", choices=("oai", "ocudu"), required=True)
    parser.add_argument("--ue", type=int, required=True, help="current CU UE ID")
    parser.add_argument("--target-du", type=int, required=True)
    parser.add_argument("--cu-log", type=Path, help="OCUDU CU log")
    parser.add_argument("--du-config-dir", type=Path, required=True)
    parser.add_argument("--amf-config", type=Path)
    parser.add_argument("--url", default="http://127.0.0.1:49160")
    args = parser.parse_args()
    try:
        request = build_handover_request(
            args.ran,
            args.ue,
            args.target_du,
            args.du_config_dir,
            args.cu_log,
            args.amf_config,
        )
        send_handover_request(request, args.url)
    except (OSError, RuntimeError, subprocess.CalledProcessError, ValueError) as error:
        raise SystemExit(f"ERROR: {error}") from error
    print(f"Successfully requested handover for UE {args.ue} to DU {args.target_du}.")


if __name__ == "__main__":
    main()

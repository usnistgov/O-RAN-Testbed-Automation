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

echo "# Script: $(realpath "$0") $@"

# Exit immediately if a command fails
set -e

OUTPUT="zmq_channel_emulator/zmq_channel_emulator.py"
SAMPLE_RATE_HZ="23040000"
SLOW_DOWN_RATIO="1"
CELL_NUMBERS=()
UE_NUMBERS=()
UE_IPS=()
VALIDATED_CELL_NUMBERS=()

usage() {
    echo "Usage: $0 --cells <cell_numbers> --ues <ue_numbers> [--output FILE] [--sample-rate-hz HZ] [--slow-down-ratio N]"
}

# Script directory from the called path, including symlinks
SCRIPT_DIR="$(cd "$(dirname "$0")" >/dev/null 2>&1 && pwd)"
PARENT_DIR=$(dirname "$SCRIPT_DIR")
case "$(basename "$PARENT_DIR")" in
Next_Generation_Node_B)
    UE_NAMESPACE_SCRIPT="$PARENT_DIR/../User_Equipment/install_scripts/get_ue_namespace_ip.sh"
    ;;
User_Equipment)
    UE_NAMESPACE_SCRIPT="$PARENT_DIR/install_scripts/get_ue_namespace_ip.sh"
    ;;
OpenAirInterface_UE)
    UE_NAMESPACE_SCRIPT="$PARENT_DIR/../../User_Equipment/install_scripts/get_ue_namespace_ip.sh"
    ;;
*)
    echo "ERROR: Unable to find get_ue_namespace_ip.sh from $PARENT_DIR." >&2
    exit 1
    ;;
esac
if [ ! -x "$UE_NAMESPACE_SCRIPT" ]; then
    echo "ERROR: UE namespace address script not found: $UE_NAMESPACE_SCRIPT" >&2
    exit 1
fi
cd "$PARENT_DIR"

APTVARS="NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive"
if ! python3 -c 'import numpy' >/dev/null 2>&1; then
    echo "Installing NumPy via apt-get..."
    sudo apt-get update
    sudo env $APTVARS apt-get install -y python3-numpy
fi

if ! python3 -c 'from PyQt5 import Qt' >/dev/null 2>&1; then
    echo "Installing PyQt5 via apt-get..."
    sudo apt-get update
    sudo env $APTVARS apt-get install -y python3-pyqt5
fi

if ! python3 -c 'from gnuradio import blocks' >/dev/null 2>&1; then
    echo "Installing GNU Radio via apt-get..."
    APTVARS="NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive"
    sudo apt-get update
    sudo env $APTVARS apt-get install -y gnuradio
fi

while [[ $# -gt 0 ]]; do
    case "$1" in
    --output)
        OUTPUT="$2"
        shift 2
        ;;
    --sample-rate-hz)
        SAMPLE_RATE_HZ="$2"
        shift 2
        ;;
    --slow-down-ratio)
        SLOW_DOWN_RATIO="$2"
        shift 2
        ;;
    --cells)
        if [ $# -lt 2 ] || [ -z "$2" ]; then
            echo "ERROR: --cells requires comma-separated cell numbers."
            usage
            exit 1
        fi
        IFS=',' read -r -a PARSED_CELL_NUMBERS <<<"$2"
        CELL_NUMBERS+=("${PARSED_CELL_NUMBERS[@]}")
        shift 2
        ;;
    --ues)
        if [ $# -lt 2 ] || [ -z "$2" ]; then
            echo "ERROR: --ues requires comma-separated UE numbers."
            usage
            exit 1
        fi
        IFS=',' read -r -a PARSED_UE_NUMBERS <<<"$2"
        for UE_NUMBER in "${PARSED_UE_NUMBERS[@]}"; do
            if ! [[ "$UE_NUMBER" =~ ^[1-9][0-9]*$ ]]; then
                echo "ERROR: --ues must contain positive integers ($UE_NUMBER)."
                exit 1
            fi
            for EXISTING_UE in "${UE_NUMBERS[@]}"; do
                if [ "$EXISTING_UE" = "$UE_NUMBER" ]; then
                    echo "ERROR: UE $UE_NUMBER was provided more than once."
                    exit 1
                fi
            done
            UE_NUMBERS+=("$UE_NUMBER")
        done
        shift 2
        ;;
    *)
        echo "ERROR: Unknown argument: $1"
        usage
        exit 1
        ;;
    esac
done

if [ ${#UE_NUMBERS[@]} -eq 0 ] || [ ${#CELL_NUMBERS[@]} -eq 0 ]; then
    usage
    exit 1
fi
if ! [[ "$SAMPLE_RATE_HZ" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERROR: --sample-rate-hz must be a positive integer ($SAMPLE_RATE_HZ)."
    exit 1
fi
if ! [[ "$SLOW_DOWN_RATIO" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERROR: --slow-down-ratio must be a positive integer ($SLOW_DOWN_RATIO)."
    exit 1
fi

for CELL_NUMBER in "${CELL_NUMBERS[@]}"; do
    if ! [[ "$CELL_NUMBER" =~ ^[1-9][0-9]*$ ]]; then
        echo "ERROR: --cells must contain positive integers ($CELL_NUMBER)."
        exit 1
    fi
    for EXISTING_CELL in "${VALIDATED_CELL_NUMBERS[@]}"; do
        if [ "$EXISTING_CELL" = "$CELL_NUMBER" ]; then
            echo "ERROR: Cell $CELL_NUMBER was provided more than once."
            exit 1
        fi
    done
    VALIDATED_CELL_NUMBERS+=("$CELL_NUMBER")
    CELL_RX_PORT=$((2000 + (CELL_NUMBER - 1) * 2))
    CELL_TX_PORT=$((CELL_RX_PORT + 1))
    if [ "$CELL_TX_PORT" -gt 65535 ]; then
        echo "ERROR: Cell $CELL_NUMBER has a ZeroMQ port above 65535."
        exit 1
    fi
done

for UE_NUMBER in "${UE_NUMBERS[@]}"; do
    UE_RX_PORT=$((2000 + UE_NUMBER * 100))
    UE_TX_PORT=$((UE_RX_PORT + 1))
    if [ "$UE_TX_PORT" -gt 65535 ]; then
        echo "ERROR: UE $UE_NUMBER has a ZeroMQ port above 65535."
        exit 1
    fi

    for CELL_NUMBER in "${CELL_NUMBERS[@]}"; do
        CELL_RX_PORT=$((2000 + (CELL_NUMBER - 1) * 2))
        CELL_TX_PORT=$((2001 + (CELL_NUMBER - 1) * 2))
        if [ "$CELL_RX_PORT" -eq "$UE_RX_PORT" ] || [ "$CELL_RX_PORT" -eq "$UE_TX_PORT" ] ||
            [ "$CELL_TX_PORT" -eq "$UE_RX_PORT" ] || [ "$CELL_TX_PORT" -eq "$UE_TX_PORT" ]; then
            echo "ERROR: Cell $CELL_NUMBER and UE $UE_NUMBER produce colliding ZeroMQ ports ($CELL_RX_PORT/$CELL_TX_PORT and $UE_RX_PORT/$UE_TX_PORT)."
            exit 1
        fi
    done
    UE_IP=$("$UE_NAMESPACE_SCRIPT" ue "$UE_NUMBER")
    UE_IPS+=("$UE_IP")
done

ZMQ_DIR="$(dirname "$OUTPUT")"
mkdir -p "$ZMQ_DIR"
if [ -L "$OUTPUT" ]; then
    rm -f "$OUTPUT"
fi
rm -f "$ZMQ_DIR/multi_ue_scenario.grc" "$ZMQ_DIR/multi_ue_scenario.grc.license" \
    "$ZMQ_DIR/multi_ue_scenario.grc.tmp" "$ZMQ_DIR/multi_ue_scenario.grc.license.tmp"

cat >"$OUTPUT" <<EOF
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

# WARNING: Auto-generated ZeroMQ Channel Emulator, overwritten with the script: ./Next_Generation_Node_B/install_scripts/generate_nist_zmq_channel_emulator.sh

EOF

CELL_COUNT=0
for CELL_NUMBER in "${CELL_NUMBERS[@]}"; do
    CELL_RX_PORT=$((2000 + (CELL_NUMBER - 1) * 2))
    CELL_TX_PORT=$((2001 + (CELL_NUMBER - 1) * 2))
    echo "# CELL_CONFIG: $CELL_NUMBER $CELL_RX_PORT $CELL_TX_PORT" >>"$OUTPUT"
done

for INDEX in "${!UE_NUMBERS[@]}"; do
    UE_NUMBER="${UE_NUMBERS[$INDEX]}"
    UE_RX_PORT=$((2000 + UE_NUMBER * 100))
    UE_TX_PORT=$((2001 + UE_NUMBER * 100))
    echo "# UE_CONFIG: $UE_NUMBER $UE_RX_PORT $UE_TX_PORT ${UE_IPS[$INDEX]}" >>"$OUTPUT"
done

cat >>"$OUTPUT" <<EOF

import argparse
import json
import os
import re
import signal
import sys
from copy import deepcopy
from http.server import BaseHTTPRequestHandler, HTTPServer
from ipaddress import IPv4Address
from socket import SHUT_RDWR
from threading import Event, Lock, Thread

import numpy as np

from PyQt5 import Qt
from PyQt5 import QtCore

from gnuradio import analog
from gnuradio import blocks
from gnuradio import gr
from gnuradio import zeromq

CELL_CONFIGS = [
EOF

for CELL_NUMBER in "${CELL_NUMBERS[@]}"; do
    CELL_RX_PORT=$((2000 + (CELL_NUMBER - 1) * 2))
    CELL_TX_PORT=$((2001 + (CELL_NUMBER - 1) * 2))
    echo "    {'number': $CELL_NUMBER, 'rx_port': $CELL_RX_PORT, 'tx_port': $CELL_TX_PORT}," >>"$OUTPUT"
done

cat >>"$OUTPUT" <<EOF
]
UE_CONFIGS = [
EOF

for INDEX in "${!UE_NUMBERS[@]}"; do
    UE_NUMBER="${UE_NUMBERS[$INDEX]}"
    UE_RX_PORT=$((2000 + UE_NUMBER * 100))
    UE_TX_PORT=$((2001 + UE_NUMBER * 100))
    echo "    {'number': $UE_NUMBER, 'rx_port': $UE_RX_PORT, 'tx_port': $UE_TX_PORT, 'ue_ip': '${UE_IPS[$INDEX]}'}," >>"$OUTPUT"
done

cat >>"$OUTPUT" <<'EOF'
]
SAMPLE_RATE_HZ = __SAMPLE_RATE_HZ__
SLOW_DOWN_RATIO = __SLOW_DOWN_RATIO__
PATH_LOSS_WARNING_DB = 12.0
PATH_LOSS_RED_DB = 50.0
PATH_LOSS_SLIDER_MAX_DB = 100.0
ZMQ_TIMEOUT = 100
ZMQ_HIGH_WATER_MARK = -1
DL_AWGN_SNR_DB = 30.0
UL_AWGN_SNR_DB = 30.0
AWGN_SNR_SLIDER_MIN_DB = -30.0
AWGN_SNR_SLIDER_MAX_DB = 100.0
PATH_ENABLED = True
PATH_LOSS_LINKED = True
DL_AWGN_ENABLED = False
UL_AWGN_ENABLED = True
IQ_GAIN_MAX = float(np.finfo(np.float32).max)
GENERAL_FIELDS = {"slow_down_ratio": 1}
CELL_FIELDS = {
    "uplink_awgn_enabled": None,
    "uplink_awgn_snr_db": -float("inf"),
}
PATH_FIELDS = {
    "enabled": None,
    "path_loss_linked": None,
    "downlink_path_loss_db": 0,
    "uplink_path_loss_db": 0,
}
UE_FIELDS = {
    "downlink_awgn_enabled": None,
    "downlink_awgn_snr_db": -float("inf"),
}


def iq_gain(db, name):
    try:
        gain = 10.0 ** (-db / 20.0)
    except OverflowError:
        gain = float("inf")
    if 0 < gain <= IQ_GAIN_MAX:
        with np.errstate(under="ignore"):
            coefficient = np.float32(gain)
        if coefficient > 0:
            return coefficient
    raise ValueError(f"{name} produces a gain outside the finite, nonzero float32 range")


def validate_fields(values, fields):
    for name, minimum in fields.items():
        value = values[name]
        if minimum is None:
            if type(value) is not bool:
                raise ValueError(f"{name} must be true or false")
        elif type(value) not in (int, float) or not -sys.float_info.max <= value <= sys.float_info.max:
            raise ValueError(f"{name} must be a finite number")
        elif value < minimum:
            raise ValueError(f"{name} must be at least {minimum}")
        elif name != "slow_down_ratio":
            iq_gain(value, name)


def update_path(path, changes):
    path.update(changes)
    if path["path_loss_linked"]:
        dl = path["downlink_path_loss_db"]
        ul = changes.get("uplink_path_loss_db", dl)
        if {"downlink_path_loss_db", "uplink_path_loss_db"} <= changes.keys() and dl != ul:
            raise ValueError("Linked path-loss values must match")
        path["downlink_path_loss_db"] = path["uplink_path_loss_db"] = ul


class awgn_mix_cc(gr.sync_block):
    def __init__(self, snr_db, enabled=True):
        gr.sync_block.__init__(
            self,
            name="Complex AWGN Mixer",
            in_sig=[np.complex64, np.complex64],
            out_sig=[np.complex64],
        )
        self.enabled = bool(enabled)
        self.set_snr_db(snr_db)

    def set_snr_db(self, snr_db):
        self.snr_gain = iq_gain(snr_db, "AWGN SNR")

    def set_enabled(self, enabled):
        self.enabled = bool(enabled)

    def work(self, input_items, output_items):
        signal_samples = input_items[0]
        noise_samples = input_items[1]
        output_samples = output_items[0]
        sample_count = len(output_samples)

        if sample_count == 0:
            return 0

        if not self.enabled:
            np.copyto(output_samples, signal_samples)
            return sample_count

        signal_power = float(np.vdot(signal_samples, signal_samples).real) / sample_count
        if signal_power <= 0.0 or not np.isfinite(signal_power):
            np.copyto(output_samples, signal_samples)
            return sample_count

        noise_gain = np.float32(np.sqrt(signal_power)) * self.snr_gain
        np.multiply(noise_samples, noise_gain, out=output_samples)
        np.add(signal_samples, output_samples, out=output_samples)
        return sample_count


class awgn_cc(gr.hier_block2):
    def __init__(self, snr_db, enabled=True):
        gr.hier_block2.__init__(
            self,
            "Complex AWGN",
            gr.io_signature(1, 1, gr.sizeof_gr_complex),
            gr.io_signature(1, 1, gr.sizeof_gr_complex),
        )
        self.enabled = False
        self.snr_db = 0.0
        self.mixer = awgn_mix_cc(0.0, False)
        self.noise_source = analog.fastnoise_source_c(
            analog.GR_GAUSSIAN,
            1.0,
            int(np.random.randint(1, 2**31 - 1)),
            8192,
        )

        self.connect(self, (self.mixer, 0))
        self.connect(self.noise_source, (self.mixer, 1))
        self.connect(self.mixer, self)

        self.set_snr_db(snr_db)
        self.set_enabled(enabled)

    def set_snr_db(self, snr_db):
        self.mixer.set_snr_db(snr_db)
        self.snr_db = snr_db

    def set_enabled(self, enabled):
        self.enabled = bool(enabled)
        self.mixer.set_enabled(self.enabled)


class ParameterSpinBox(Qt.QDoubleSpinBox):
    def __init__(self):
        super().__init__()
        limit = sys.float_info.max
        self.number_validator = Qt.QDoubleValidator(-limit, limit, 323, self)
        self.number_validator.setLocale(QtCore.QLocale.c())
        self.setDecimals(323)
        self.setRange(-limit, limit)

    def textFromValue(self, value):
        return str(value)

    def valueFromText(self, text):
        return QtCore.QLocale.c().toDouble(text)[0]

    def validate(self, text, position):
        return self.number_validator.validate(text, position)


class SliderSpinBox(Qt.QWidget):
    valueChanged = QtCore.pyqtSignal(float)

    def __init__(self, minimum, maximum, step, value):
        Qt.QWidget.__init__(self)
        self.minimum = float(minimum)
        self.maximum = float(maximum)
        self.step = float(step)

        layout = Qt.QHBoxLayout(self)
        layout.setContentsMargins(0, 0, 0, 0)
        self.slider = Qt.QSlider(QtCore.Qt.Horizontal)
        self.slider.setRange(0, int(round((maximum - minimum) / step)))
        self.slider.setTracking(False)
        self.slider.setSizePolicy(Qt.QSizePolicy.Ignored, Qt.QSizePolicy.Fixed)
        self.spin_box = ParameterSpinBox()
        self.spin_box.setSingleStep(step)
        self.spin_box.setKeyboardTracking(False)
        layout.addWidget(self.slider, 1)
        layout.addWidget(self.spin_box)

        self.slider.valueChanged.connect(self._slider_changed)
        self.spin_box.valueChanged.connect(self._spin_box_changed)
        self.set_value(value)

    def _slider_changed(self, slider_value):
        value = self.minimum + slider_value * self.step
        self.spin_box.blockSignals(True)
        self.spin_box.setValue(value)
        self.spin_box.blockSignals(False)
        self.valueChanged.emit(float(value))

    def _spin_box_changed(self, value):
        with QtCore.QSignalBlocker(self.slider):
            self.set_slider_position(value)
        self.valueChanged.emit(float(value))

    def set_slider_position(self, value):
        value = min(max(value, self.minimum), self.maximum)
        self.slider.setValue(int(round((value - self.minimum) / self.step)))

    def set_value(self, value):
        with QtCore.QSignalBlocker(self.slider), QtCore.QSignalBlocker(self.spin_box):
            self.set_slider_position(value)
            self.spin_box.setValue(value)


class zmq_channel_emulator(gr.top_block):
    def __init__(self):
        try:
            gr.top_block.__init__(
                self, "ZeroMQ Channel Emulator", catch_exceptions=True
            )
        except TypeError:
            gr.top_block.__init__(self, "ZeroMQ Channel Emulator")
        self.samp_rate = SAMPLE_RATE_HZ
        self.configuration_lock = Lock()
        self.default_state = {
            "version": 1,
            "cell_numbers": [cell["number"] for cell in CELL_CONFIGS],
            "ue_numbers": [ue["number"] for ue in UE_CONFIGS],
            "slow_down_ratio": SLOW_DOWN_RATIO,
            "cells": {},
        }
        for cell_index, cell in enumerate(CELL_CONFIGS):
            links = {}
            self.default_state["cells"][str(cell["number"])] = {
                "uplink_awgn_enabled": UL_AWGN_ENABLED,
                "uplink_awgn_snr_db": UL_AWGN_SNR_DB,
                "ues": links,
            }
            for ue in UE_CONFIGS:
                ue_number = ue["number"]
                path_loss_db = 0 if cell_index == (ue_number - 1) % len(CELL_CONFIGS) else 12
                links[str(ue_number)] = {
                    "enabled": PATH_ENABLED,
                    "path_loss_linked": PATH_LOSS_LINKED,
                    "downlink_path_loss_db": path_loss_db,
                    "uplink_path_loss_db": path_loss_db,
                    "downlink_awgn_enabled": DL_AWGN_ENABLED,
                    "downlink_awgn_snr_db": DL_AWGN_SNR_DB,
                }
        self.state = deepcopy(self.default_state)

        self.gnb_dl_sources = {}
        self.gnb_ul_sinks = {}
        self.dl_throttles = {}
        self.ue_dl_sinks = {}
        self.ue_ul_sources = {}
        self.ue_dl_adds = {}
        self.cell_ul_adds = {}
        self.dl_awgn = {}
        self.cell_ul_awgn = {}
        self.dl_gains = {}
        self.ul_gains = {}
        sample_rate = self.throttle_sample_rate(SLOW_DOWN_RATIO)

        status = (
            f"ZeroMQ Channel Emulator sample_rate={SAMPLE_RATE_HZ} "
            f"slow_down_ratio={SLOW_DOWN_RATIO} cells={len(CELL_CONFIGS)} "
            f"ues={len(UE_CONFIGS)}"
        )
        print(status, flush=True)

        for cell in CELL_CONFIGS:
            cell_number = cell["number"]
            status = (
                f"ZeroMQ Channel Emulator Cell{cell_number} gNB DL source "
                f"tcp://127.0.0.1:{cell['rx_port']} UL sink "
                f"tcp://127.0.0.1:{cell['tx_port']}"
            )
            print(status, flush=True)
            self.gnb_dl_sources[cell_number] = zeromq.req_source(
                gr.sizeof_gr_complex,
                1,
                f"tcp://127.0.0.1:{cell['rx_port']}",
                ZMQ_TIMEOUT,
                False,
                ZMQ_HIGH_WATER_MARK,
            )
            self.gnb_ul_sinks[cell_number] = zeromq.rep_sink(
                gr.sizeof_gr_complex,
                1,
                f"tcp://127.0.0.1:{cell['tx_port']}",
                ZMQ_TIMEOUT,
                False,
                ZMQ_HIGH_WATER_MARK,
            )
            self.dl_throttles[cell_number] = blocks.throttle(
                gr.sizeof_gr_complex, sample_rate, True
            )
            self.cell_ul_adds[cell_number] = blocks.add_vcc(1)
            self.cell_ul_awgn[cell_number] = awgn_cc(
                UL_AWGN_SNR_DB,
                UL_AWGN_ENABLED,
            )

        for ue in UE_CONFIGS:
            ue_number = ue["number"]
            status = (
                f"ZeroMQ Channel Emulator UE{ue_number} DL sink "
                f"tcp://*:{ue['rx_port']} UL source "
                f"tcp://{ue['ue_ip']}:{ue['tx_port']}"
            )
            print(status, flush=True)
            self.ue_dl_adds[ue_number] = blocks.add_vcc(1)
            self.dl_awgn[ue_number] = awgn_cc(
                DL_AWGN_SNR_DB,
                DL_AWGN_ENABLED,
            )
            self.ue_dl_sinks[ue_number] = zeromq.rep_sink(
                gr.sizeof_gr_complex,
                1,
                f"tcp://*:{ue['rx_port']}",
                ZMQ_TIMEOUT,
                False,
                ZMQ_HIGH_WATER_MARK,
            )
            self.ue_ul_sources[ue_number] = zeromq.req_source(
                gr.sizeof_gr_complex,
                1,
                f"tcp://{ue['ue_ip']}:{ue['tx_port']}",
                ZMQ_TIMEOUT,
                False,
                ZMQ_HIGH_WATER_MARK,
            )

        for cell in CELL_CONFIGS:
            cell_number = cell["number"]
            self.connect(
                (self.gnb_dl_sources[cell_number], 0),
                (self.dl_throttles[cell_number], 0),
            )
            self.connect(
                (self.cell_ul_adds[cell_number], 0),
                (self.cell_ul_awgn[cell_number], 0),
            )
            self.connect(
                (self.cell_ul_awgn[cell_number], 0),
                (self.gnb_ul_sinks[cell_number], 0),
            )

        for ue in UE_CONFIGS:
            ue_number = ue["number"]
            self.connect(
                (self.ue_dl_adds[ue_number], 0),
                (self.dl_awgn[ue_number], 0),
            )
            self.connect(
                (self.dl_awgn[ue_number], 0),
                (self.ue_dl_sinks[ue_number], 0),
            )

        for ue_index, ue in enumerate(UE_CONFIGS):
            ue_number = ue["number"]
            for cell_index, cell in enumerate(CELL_CONFIGS):
                cell_number = cell["number"]
                path_key = (cell_number, ue_number)
                path = self.state["cells"][str(cell_number)]["ues"][str(ue_number)]
                dl_gain = self.path_gain(path, "downlink_path_loss_db")
                ul_gain = self.path_gain(path, "uplink_path_loss_db")
                self.dl_gains[path_key] = blocks.multiply_const_cc(dl_gain)
                self.ul_gains[path_key] = blocks.multiply_const_cc(ul_gain)

                self.connect(
                    (self.dl_throttles[cell_number], 0), (self.dl_gains[path_key], 0)
                )
                self.connect(
                    (self.dl_gains[path_key], 0),
                    (self.ue_dl_adds[ue_number], cell_index),
                )
                self.connect(
                    (self.ue_ul_sources[ue_number], 0), (self.ul_gains[path_key], 0)
                )
                self.connect(
                    (self.ul_gains[path_key], 0),
                    (self.cell_ul_adds[cell_number], ue_index),
                )

    @staticmethod
    def path_gain(path, field):
        return float(iq_gain(path[field], field)) if path["enabled"] else 0.0

    def throttle_sample_rate(self, ratio):
        try:
            rate = self.samp_rate / ratio
        except OverflowError:
            raise ValueError("Sample rate or slow_down_ratio is too large") from None

        # The throttle sleeps for a batch of samples; keep that wait within stop.sh's grace period
        batch_size = max((block.max_output_buffer(0) for block in self.dl_throttles.values()), default=0)
        if batch_size <= 0:
            buffer_bytes = gr.prefs().get_long("DEFAULT", "buffer_size", 32768)
            batch_size = 2 * buffer_bytes // gr.sizeof_gr_complex
        minimum_rate = max(1, batch_size) / 10
        if not minimum_rate <= rate <= sys.float_info.max:
            raise ValueError(f"slow_down_ratio must leave a sample rate of at least {minimum_rate:g} Hz for shutdown")
        return rate

    def scenario_state(self):
        with self.configuration_lock:
            return deepcopy(self.state)

    def validate_scenario(self, state):
        defaults = self.default_state
        if state.keys() != defaults.keys() or type(state["version"]) is not int or state["version"] != 1:
            raise ValueError("Expected a version 1 scenario")
        for field in ("cell_numbers", "ue_numbers"):
            numbers = state[field]
            if numbers != defaults[field] or any(type(number) is not int for number in numbers):
                raise ValueError(f"Scenario does not match the current {field}")
        validate_fields(state, GENERAL_FIELDS)
        self.throttle_sample_rate(state["slow_down_ratio"])
        cells = state["cells"]
        if not isinstance(cells, dict) or cells.keys() != defaults["cells"].keys():
            raise ValueError("Scenario must contain settings for each configured cell")
        downlink_noise = {}
        for cell_number, cell in cells.items():
            if not isinstance(cell, dict) or cell.keys() != CELL_FIELDS.keys() | {"ues"}:
                raise ValueError(f"Invalid settings for cell {cell_number}")
            validate_fields(cell, CELL_FIELDS)
            links = cell["ues"]
            if not isinstance(links, dict) or links.keys() != defaults["cells"][cell_number]["ues"].keys():
                raise ValueError(f"Cell {cell_number} must contain settings for each configured UE")
            for ue_number, path in links.items():
                if not isinstance(path, dict) or path.keys() != PATH_FIELDS.keys() | UE_FIELDS.keys():
                    raise ValueError(f"Invalid path settings for cell {cell_number}, UE {ue_number}")
                validate_fields(path, PATH_FIELDS)
                validate_fields(path, UE_FIELDS)
                if path["path_loss_linked"] and path["downlink_path_loss_db"] != path["uplink_path_loss_db"]:
                    raise ValueError("Linked path-loss values must match")
                noise = tuple(path[field] for field in UE_FIELDS)
                if downlink_noise.setdefault(ue_number, noise) != noise:
                    raise ValueError("Downlink AWGN settings must match across cells for each UE")

    def edit_scenario(self, edit):
        # Validate the complete change before updating any live blocks
        with self.configuration_lock:
            state = deepcopy(self.state)
            edit(state)
            self.validate_scenario(state)
            self.apply_state(state)
            self.state = state
            return deepcopy(state)

    def apply_state(self, state):
        if state["slow_down_ratio"] != self.state["slow_down_ratio"]:
            for throttle in self.dl_throttles.values():
                throttle.set_sample_rate(self.samp_rate / state["slow_down_ratio"])
        for cell_number, cell in state["cells"].items():
            previous = self.state["cells"][cell_number]
            for field, setter in (
                ("uplink_awgn_enabled", self.cell_ul_awgn[int(cell_number)].set_enabled),
                ("uplink_awgn_snr_db", self.cell_ul_awgn[int(cell_number)].set_snr_db),
            ):
                if cell[field] != previous[field]:
                    setter(cell[field])
            for ue_number, path in cell["ues"].items():
                key = (int(cell_number), int(ue_number))
                old_path = previous["ues"][ue_number]
                for field, gain in (
                    ("downlink_path_loss_db", self.dl_gains[key]),
                    ("uplink_path_loss_db", self.ul_gains[key]),
                ):
                    if path["enabled"] != old_path["enabled"] or path[field] != old_path[field]:
                        gain.set_k(self.path_gain(path, field))
        first_cell = str(state["cell_numbers"][0])
        for ue_number, path in state["cells"][first_cell]["ues"].items():
            old_path = self.state["cells"][first_cell]["ues"][ue_number]
            noise = self.dl_awgn[int(ue_number)]
            if path["downlink_awgn_enabled"] != old_path["downlink_awgn_enabled"]:
                noise.set_enabled(path["downlink_awgn_enabled"])
            if path["downlink_awgn_snr_db"] != old_path["downlink_awgn_snr_db"]:
                noise.set_snr_db(path["downlink_awgn_snr_db"])

    def configure(self, action, data):
        if not isinstance(data, dict):
            raise ValueError("Expected a JSON object")

        def edit(state):
            if action == "scenario":
                state.clear()
                state.update(deepcopy(data))
                return
            if action == "reset":
                if data:
                    raise ValueError("Reset does not take any parameters")
                state.update(deepcopy(self.default_state))
                return

            fields = data.copy()
            cells = state["cells"]
            if action in ("cell", "path"):
                number = fields.pop("cell", None)
                if type(number) is not int or str(number) not in cells:
                    raise ValueError("cell must be a configured cell number")
                cell = cells[str(number)]
            if action in ("ue", "path"):
                number = fields.pop("ue", None)
                if type(number) is not int or number not in state["ue_numbers"]:
                    raise ValueError("ue must be a configured UE number")
                ue_key = str(number)

            allowed = {"general": GENERAL_FIELDS, "cell": CELL_FIELDS, "ue": UE_FIELDS, "path": PATH_FIELDS}
            if not fields or not fields.keys() <= allowed[action].keys():
                raise ValueError("Expected one or more of: " + ", ".join(allowed[action]))
            validate_fields(fields, {name: allowed[action][name] for name in fields})
            if action == "general":
                state.update(fields)
            elif action == "cell":
                cell.update(fields)
            elif action == "ue":
                for cell in cells.values():
                    cell["ues"][ue_key].update(fields)
            else:
                update_path(cell["ues"][ue_key], fields)

        return self.edit_scenario(edit)


class ChannelEmulatorWindow(Qt.QWidget):
    configuration_changed = QtCore.pyqtSignal()

    def __init__(self, emulator, http_control):
        super().__init__()
        self.emulator = emulator
        self.http_control = http_control
        self.state = emulator.scenario_state()
        self.path_enabled_checkboxes = {}
        self.path_loss_linked_checkboxes = {}
        self.dl_path_loss_controls = {}
        self.ul_path_loss_controls = {}
        self.dl_awgn_enabled_checkboxes = {}
        self.dl_awgn_snr_controls = {}
        self.ul_awgn_enabled_checkboxes = {}
        self.ul_awgn_snr_controls = {}
        self.topology_items = {}
        self.cell_scroll_areas = {}
        self.link_groups = {}
        self.selected_topology_path = None
        self.highlighted_link_group = None

        self.setWindowTitle("ZeroMQ Channel Emulator")
        self.resize(540, 600)
        self.top_layout = Qt.QVBoxLayout(self)
        self.top_layout.setContentsMargins(6, 6, 6, 6)
        self.top_layout.setSpacing(4)
        self.build_interface()
        self.settings = Qt.QSettings("GNU Radio", "zmq_channel_emulator")
        geometry = self.settings.value("geometry")
        if isinstance(geometry, QtCore.QByteArray):
            self.restoreGeometry(geometry)
        self.configuration_changed.connect(self.refresh_controls, QtCore.Qt.QueuedConnection)

    def fit_to_screen(self):
        available = self.screen().availableGeometry()
        if available.height() <= 600 and self.fontInfo().pointSizeF() > 11:
            font = self.font()
            font.setPointSize(11)
            self.setFont(font)
            self.top_layout.activate()
        margins = self.frameGeometry().size() - self.size()
        self.resize(
            min(self.width(), available.width() - margins.width()),
            min(self.height(), available.height() - margins.height()),
        )
        frame = self.frameGeometry()
        self.move(
            max(available.left(), min(frame.left(), available.right() - frame.width() + 1)),
            max(available.top(), min(frame.top(), available.bottom() - frame.height() + 1)),
        )

    def configure(self, action, **data):
        try:
            self.emulator.configure(action, data)
        except ValueError as error:
            self.refresh_controls(force=True)
            Qt.QMessageBox.warning(self, "Invalid Channel Setting", str(error))
        else:
            self.refresh_controls()

    def edit_scenario(self, edit):
        try:
            self.emulator.edit_scenario(edit)
        except ValueError as error:
            Qt.QMessageBox.warning(self, "Invalid Channel Setting", str(error))
        self.refresh_controls()

    def build_interface(self):
        self.topology_table = Qt.QTableWidget(len(UE_CONFIGS), len(CELL_CONFIGS) + 1)
        self.topology_table.setHorizontalHeaderLabels(
            [""] + [f"Cell {cell['number']}" for cell in CELL_CONFIGS]
        )
        self.topology_table.verticalHeader().setVisible(False)
        self.topology_table.setEditTriggers(Qt.QAbstractItemView.NoEditTriggers)
        self.topology_table.setSelectionMode(Qt.QAbstractItemView.NoSelection)
        self.topology_table.cellClicked.connect(self.show_topology_item)
        self.topology_table.horizontalHeader().setSectionsClickable(True)
        self.topology_table.horizontalHeader().sectionClicked.connect(
            self.show_topology_cell
        )
        self.topology_table.setWordWrap(False)
        self.topology_table.setTextElideMode(QtCore.Qt.ElideNone)
        self.topology_table.horizontalHeader().setSectionResizeMode(
            Qt.QHeaderView.ResizeToContents
        )
        self.topology_table.horizontalHeader().setStretchLastSection(True)
        self.topology_table.verticalHeader().setSectionResizeMode(Qt.QHeaderView.ResizeToContents)
        for row, ue in enumerate(UE_CONFIGS):
            ue_item = Qt.QTableWidgetItem(f"UE {ue['number']}")
            ue_item.setTextAlignment(QtCore.Qt.AlignCenter)
            ue_item.setBackground(Qt.QColor(240, 240, 240))
            self.topology_table.setItem(row, 0, ue_item)

        general_layout = Qt.QHBoxLayout()
        general_layout.setContentsMargins(0, 0, 0, 0)
        self.slow_down_ratio_control = SliderSpinBox(1, 20, 0.5, self.state["slow_down_ratio"])
        self.slow_down_ratio_control.valueChanged.connect(lambda value: self.configure("general", slow_down_ratio=value))
        general_layout.addWidget(Qt.QLabel("Time slowdown ratio"))
        general_layout.addWidget(self.slow_down_ratio_control, 1)
        actions_button = Qt.QToolButton()
        actions_button.setText("More Actions")
        actions_button.setPopupMode(Qt.QToolButton.InstantPopup)
        actions_menu = Qt.QMenu(actions_button)

        copy_ue_menu = actions_menu.addMenu("Copy Selected UE Settings to")
        self.copy_ue_actions = {}
        for ue in UE_CONFIGS:
            action = copy_ue_menu.addAction(f"UE {ue['number']}")
            self.copy_ue_actions[ue["number"]] = action
            action.triggered.connect(
                lambda checked=False, ue_number=ue["number"]: self.copy_selected_ue(
                    ue_number
                )
            )

        copy_cell_menu = actions_menu.addMenu("Copy Current Cell to")
        self.copy_cell_actions = {}
        for cell in CELL_CONFIGS:
            action = copy_cell_menu.addAction(f"Cell {cell['number']}")
            self.copy_cell_actions[cell["number"]] = action
            action.triggered.connect(
                lambda checked=False, cell_number=cell[
                    "number"
                ]: self.copy_current_cell(cell_number)
            )

        actions_menu.addAction(
            "Set Path Loss for Current Cell", self.set_current_cell_path_loss
        )
        actions_menu.addSeparator()
        self.awgn_action = actions_menu.addAction("")
        self.awgn_action.triggered.connect(self.toggle_current_cell_awgn)
        self.path_loss_link_action = actions_menu.addAction("")
        self.path_loss_link_action.triggered.connect(
            self.toggle_current_cell_path_loss_linked
        )
        actions_menu.addSeparator()
        self.http_action = actions_menu.addAction("")
        self.http_action.triggered.connect(self.toggle_http_control)
        actions_menu.aboutToShow.connect(self.update_actions_menu)
        actions_button.setMenu(actions_menu)
        general_layout.addWidget(actions_button)
        self.top_layout.addLayout(general_layout)

        splitter = Qt.QSplitter(QtCore.Qt.Vertical)
        splitter.setChildrenCollapsible(False)
        self.cell_tabs = Qt.QTabWidget()
        splitter.addWidget(self.topology_table)
        splitter.addWidget(self.cell_tabs)
        splitter.setSizes([120, 400])
        self.top_layout.addWidget(splitter, 1)
        for cell in CELL_CONFIGS:
            self.build_cell_tab(cell["number"])

        action_layout = Qt.QHBoxLayout()
        action_layout.setContentsMargins(0, 0, 0, 0)
        save_button = Qt.QPushButton("Save")
        save_button.clicked.connect(lambda checked=False: self.save_scenario())
        action_layout.addWidget(save_button, 2)

        load_button = Qt.QPushButton("Load")
        load_button.clicked.connect(lambda checked=False: self.load_scenario())
        action_layout.addWidget(load_button, 2)

        reset_all_button = Qt.QPushButton("Reset All")
        reset_all_button.clicked.connect(lambda checked=False: self.configure("reset"))
        action_layout.addWidget(reset_all_button, 2)

        self.reset_cell_button = Qt.QPushButton()
        self.reset_cell_button.clicked.connect(
            lambda checked=False: self.reset_current_cell()
        )
        action_layout.addWidget(self.reset_cell_button, 3)
        self.top_layout.addLayout(action_layout)

        self.cell_tabs.currentChanged.connect(self.update_reset_cell_button)
        self.update_reset_cell_button(self.cell_tabs.currentIndex())
        self.update_topology()

    def build_cell_tab(self, cell_number):
        cell = self.state["cells"][str(cell_number)]
        tab = Qt.QWidget()
        tab_layout = Qt.QVBoxLayout(tab)
        tab_layout.setContentsMargins(4, 4, 4, 4)
        scroll_area = Qt.QScrollArea()
        scroll_area.setWidgetResizable(True)
        self.cell_scroll_areas[cell_number] = scroll_area
        scroll_content = Qt.QWidget()
        controls_layout = Qt.QVBoxLayout(scroll_content)
        controls_layout.setContentsMargins(4, 4, 4, 4)

        receiver_group = Qt.QGroupBox("Uplink")
        receiver_layout = Qt.QGridLayout(receiver_group)
        receiver_layout.setColumnStretch(1, 1)
        ul_awgn_enabled = Qt.QCheckBox("Enable uplink AWGN")
        ul_awgn_enabled.setChecked(cell["uplink_awgn_enabled"])
        ul_awgn_enabled.toggled.connect(
            lambda enabled: self.configure("cell", cell=cell_number, uplink_awgn_enabled=enabled)
        )
        self.ul_awgn_enabled_checkboxes[cell_number] = ul_awgn_enabled
        receiver_layout.addWidget(ul_awgn_enabled, 0, 0, 1, 2)

        ul_awgn_snr_control = SliderSpinBox(
            AWGN_SNR_SLIDER_MIN_DB,
            AWGN_SNR_SLIDER_MAX_DB,
            0.1,
            cell["uplink_awgn_snr_db"],
        )
        ul_awgn_snr_control.setEnabled(cell["uplink_awgn_enabled"])
        ul_awgn_snr_control.valueChanged.connect(
            lambda value: self.configure("cell", cell=cell_number, uplink_awgn_snr_db=value)
        )
        self.ul_awgn_snr_controls[cell_number] = ul_awgn_snr_control
        receiver_layout.addWidget(Qt.QLabel("Uplink AWGN SNR [dB]"), 1, 0)
        receiver_layout.addWidget(ul_awgn_snr_control, 1, 1)
        controls_layout.addWidget(receiver_group)

        for ue in UE_CONFIGS:
            ue_number = ue["number"]
            path_key = (cell_number, ue_number)
            path = cell["ues"][str(ue_number)]
            link_group = Qt.QGroupBox(f"UE {ue_number}")
            self.link_groups[path_key] = link_group
            link_layout = Qt.QGridLayout(link_group)
            link_layout.setColumnStretch(1, 1)

            path_enabled = Qt.QCheckBox("Enable path")
            path_enabled.setChecked(path["enabled"])
            path_enabled.toggled.connect(
                lambda enabled, ue_number=ue_number: self.configure(
                    "path", cell=cell_number, ue=ue_number, enabled=enabled
                )
            )
            self.path_enabled_checkboxes[path_key] = path_enabled
            link_layout.addWidget(path_enabled, 0, 0, 1, 2)

            path_loss_linked = Qt.QCheckBox("Link uplink and downlink path loss")
            path_loss_linked.setChecked(path["path_loss_linked"])
            path_loss_linked.toggled.connect(
                lambda linked, ue_number=ue_number: self.configure(
                    "path", cell=cell_number, ue=ue_number, path_loss_linked=linked
                )
            )
            self.path_loss_linked_checkboxes[path_key] = path_loss_linked
            link_layout.addWidget(path_loss_linked, 1, 0, 1, 2)

            dl_path_loss_control = SliderSpinBox(
                0, PATH_LOSS_SLIDER_MAX_DB, 0.1, path["downlink_path_loss_db"]
            )
            dl_path_loss_control.valueChanged.connect(
                lambda value, ue_number=ue_number: self.configure(
                    "path", cell=cell_number, ue=ue_number, downlink_path_loss_db=value
                )
            )
            self.dl_path_loss_controls[path_key] = dl_path_loss_control
            link_layout.addWidget(Qt.QLabel("Downlink path loss [dB]"), 2, 0)
            link_layout.addWidget(dl_path_loss_control, 2, 1)

            ul_path_loss_control = SliderSpinBox(
                0, PATH_LOSS_SLIDER_MAX_DB, 0.1, path["uplink_path_loss_db"]
            )
            ul_path_loss_control.valueChanged.connect(
                lambda value, ue_number=ue_number: self.configure(
                    "path", cell=cell_number, ue=ue_number, uplink_path_loss_db=value
                )
            )
            self.ul_path_loss_controls[path_key] = ul_path_loss_control
            link_layout.addWidget(Qt.QLabel("Uplink path loss [dB]"), 3, 0)
            link_layout.addWidget(ul_path_loss_control, 3, 1)

            dl_awgn_enabled = Qt.QCheckBox("Enable downlink AWGN")
            dl_awgn_enabled.setChecked(path["downlink_awgn_enabled"])
            dl_awgn_enabled.toggled.connect(
                lambda enabled, ue_number=ue_number: self.configure(
                    "ue", ue=ue_number, downlink_awgn_enabled=enabled
                )
            )
            self.dl_awgn_enabled_checkboxes[path_key] = dl_awgn_enabled
            link_layout.addWidget(dl_awgn_enabled, 4, 0, 1, 2)

            dl_awgn_snr_control = SliderSpinBox(
                AWGN_SNR_SLIDER_MIN_DB,
                AWGN_SNR_SLIDER_MAX_DB,
                0.1,
                path["downlink_awgn_snr_db"],
            )
            dl_awgn_snr_control.setEnabled(path["downlink_awgn_enabled"])
            dl_awgn_snr_control.valueChanged.connect(
                lambda value, ue_number=ue_number: self.configure(
                    "ue", ue=ue_number, downlink_awgn_snr_db=value
                )
            )
            self.dl_awgn_snr_controls[path_key] = dl_awgn_snr_control
            link_layout.addWidget(Qt.QLabel("Downlink AWGN SNR [dB]"), 5, 0)
            link_layout.addWidget(dl_awgn_snr_control, 5, 1)
            controls_layout.addWidget(link_group)

        controls_layout.addStretch(1)
        scroll_area.setWidget(scroll_content)
        tab_layout.addWidget(scroll_area, 1)
        self.cell_tabs.addTab(tab, f"Cell {cell_number}")

    def set_selected_topology_path(self, path_key):
        previous_path = self.selected_topology_path
        if self.highlighted_link_group is not None:
            self.highlighted_link_group.setStyleSheet("")
            self.highlighted_link_group = None

        self.selected_topology_path = path_key
        if previous_path is not None:
            self.update_topology_entry(previous_path)
        if path_key is not None:
            self.highlighted_link_group = self.link_groups[path_key]
            self.highlighted_link_group.setStyleSheet(
                "QGroupBox { background-color: #dceeff; border: 1px solid #79a8d8; "
                "margin-top: 8px; } QGroupBox::title { subcontrol-origin: margin; "
                "left: 8px; padding: 0 3px; }"
            )
            self.update_topology_entry(path_key)

    def show_topology_item(self, row, column):
        if not 0 <= row < len(UE_CONFIGS):
            return
        if column == 0:
            self.set_selected_topology_path(None)
        elif 0 < column <= len(CELL_CONFIGS):
            cell_number = CELL_CONFIGS[column - 1]["number"]
            ue_number = UE_CONFIGS[row]["number"]
            path_key = (cell_number, ue_number)
            self.cell_tabs.setCurrentIndex(column - 1)
            if self.selected_topology_path == path_key:
                self.set_selected_topology_path(None)
                return
            self.set_selected_topology_path(path_key)
            scroll_area = self.cell_scroll_areas[cell_number]
            scroll_area.ensureWidgetVisible(self.link_groups[path_key], 0, 8)

    def show_topology_cell(self, column):
        self.set_selected_topology_path(None)
        if 0 < column <= len(CELL_CONFIGS):
            self.cell_tabs.setCurrentIndex(column - 1)

    def copy_selected_ue(self, target_ue_number):
        if self.selected_topology_path is None:
            return
        cell, source_ue = map(str, self.selected_topology_path)
        target_ue = str(target_ue_number)

        def copy_ue(state):
            cells = state["cells"]
            source = cells[cell]["ues"][source_ue]
            cells[cell]["ues"][target_ue] = source.copy()
            for cell_state in cells.values():
                cell_state["ues"][target_ue].update({field: source[field] for field in UE_FIELDS})

        self.edit_scenario(copy_ue)

    def copy_current_cell(self, target_cell_number):
        source = str(CELL_CONFIGS[self.cell_tabs.currentIndex()]["number"])
        target = str(target_cell_number)
        if source != target:
            def copy_cell(state):
                state["cells"][target] = deepcopy(state["cells"][source])

            self.edit_scenario(copy_cell)

    def set_current_cell_path_loss(self):
        cell_key = str(CELL_CONFIGS[self.cell_tabs.currentIndex()]["number"])
        text, accepted = Qt.QInputDialog.getText(
            self, "Set Path Loss", "Uplink and downlink path loss [dB]", text="0"
        )
        if not accepted:
            return

        def set_loss(state):
            path_loss_db = float(text)
            for path in state["cells"][cell_key]["ues"].values():
                update_path(path, {"downlink_path_loss_db": path_loss_db, "uplink_path_loss_db": path_loss_db})

        self.edit_scenario(set_loss)

    def update_actions_menu(self):
        current_cell = CELL_CONFIGS[self.cell_tabs.currentIndex()]["number"]
        selected_ue = (
            self.selected_topology_path[1]
            if self.selected_topology_path is not None
            else None
        )
        for ue_number, action in self.copy_ue_actions.items():
            action.setEnabled(selected_ue is not None and ue_number != selected_ue)
        for cell_number, action in self.copy_cell_actions.items():
            action.setEnabled(cell_number != current_cell)

        cell = self.state["cells"][str(current_cell)]
        awgn_action = "Disable" if cell["uplink_awgn_enabled"] else "Enable"
        self.awgn_action.setText(f"{awgn_action} Uplink AWGN for Current Cell")
        linked = all(path["path_loss_linked"] for path in cell["ues"].values())
        path_loss_action = "Unlink" if linked else "Link"
        self.path_loss_link_action.setText(f"{path_loss_action} Path Loss for Current Cell")

        action = "Enable" if self.http_control.server is None else "Disable"
        self.http_action.setText(f"{action} HTTP Control ({self.http_control.address})")

    def toggle_http_control(self):
        if self.http_control.server is not None:
            self.http_control.stop()
        else:
            try:
                self.http_control.start(self.configuration_changed)
            except (OSError, RuntimeError) as error:
                Qt.QMessageBox.warning(self, "HTTP Control", f"Unable to start HTTP control: {error}")
            else:
                if not self.http_control.bind_address.is_loopback:
                    Qt.QMessageBox.information(self, "HTTP Control", "Use HTTP control only on trusted testbed networks.")
        self.update_actions_menu()

    def toggle_current_cell_awgn(self):
        cell_key = str(CELL_CONFIGS[self.cell_tabs.currentIndex()]["number"])

        def toggle_awgn(state):
            cell = state["cells"][cell_key]
            cell["uplink_awgn_enabled"] = not cell["uplink_awgn_enabled"]

        self.edit_scenario(toggle_awgn)

    def toggle_current_cell_path_loss_linked(self):
        cell_key = str(CELL_CONFIGS[self.cell_tabs.currentIndex()]["number"])

        def toggle_linked(state):
            paths = state["cells"][cell_key]["ues"].values()
            linked = not all(path["path_loss_linked"] for path in paths)
            for path in paths:
                update_path(path, {"path_loss_linked": linked})

        self.edit_scenario(toggle_linked)

    def refresh_controls(self, force=False):
        state = self.emulator.scenario_state()
        if not force and state == self.state:
            return
        self.state = state
        self.slow_down_ratio_control.set_value(state["slow_down_ratio"])
        for cell_key, cell in state["cells"].items():
            cell_number = int(cell_key)
            checkbox = self.ul_awgn_enabled_checkboxes[cell_number]
            control = self.ul_awgn_snr_controls[cell_number]
            with QtCore.QSignalBlocker(checkbox):
                checkbox.setChecked(cell["uplink_awgn_enabled"])
            control.setEnabled(cell["uplink_awgn_enabled"])
            control.set_value(cell["uplink_awgn_snr_db"])
            for ue_key, path in cell["ues"].items():
                path_key = (cell_number, int(ue_key))
                for checkbox, field in (
                    (self.path_enabled_checkboxes[path_key], "enabled"),
                    (self.path_loss_linked_checkboxes[path_key], "path_loss_linked"),
                    (self.dl_awgn_enabled_checkboxes[path_key], "downlink_awgn_enabled"),
                ):
                    with QtCore.QSignalBlocker(checkbox):
                        checkbox.setChecked(path[field])
                self.dl_path_loss_controls[path_key].set_value(path["downlink_path_loss_db"])
                self.ul_path_loss_controls[path_key].set_value(path["uplink_path_loss_db"])
                control = self.dl_awgn_snr_controls[path_key]
                control.setEnabled(path["downlink_awgn_enabled"])
                control.set_value(path["downlink_awgn_snr_db"])
        self.update_topology()

    def update_topology(self):
        for row, ue in enumerate(UE_CONFIGS):
            for column, cell in enumerate(CELL_CONFIGS, start=1):
                path_key = (cell["number"], ue["number"])
                self.update_topology_entry(path_key, row, column)

    def update_topology_entry(self, path_key, row=None, column=None):
        if row is None:
            ue_numbers = [ue["number"] for ue in UE_CONFIGS]
            row = ue_numbers.index(path_key[1])
        if column is None:
            cell_numbers = [cell["number"] for cell in CELL_CONFIGS]
            column = cell_numbers.index(path_key[0]) + 1

        item = self.topology_items.get(path_key)
        if item is None:
            item = Qt.QTableWidgetItem()
            item.setTextAlignment(QtCore.Qt.AlignCenter)
            self.topology_items[path_key] = item
            self.topology_table.setItem(row, column, item)

        cell = self.state["cells"][str(path_key[0])]
        path = cell["ues"][str(path_key[1])]
        dl_loss = path["downlink_path_loss_db"]
        ul_loss = path["uplink_path_loss_db"]
        enabled = path["enabled"]
        ul_awgn_enabled = cell["uplink_awgn_enabled"]
        dl_awgn_enabled = path["downlink_awgn_enabled"]
        details = [f"{ul_loss:.1f}/{dl_loss:.1f} dB"]
        if not enabled:
            details.append("Off")
        ul_awgn_state = "On" if ul_awgn_enabled else "Off"
        dl_awgn_state = "On" if dl_awgn_enabled else "Off"
        details.append(f"AWGN: {ul_awgn_state}/{dl_awgn_state}")
        item.setText("\n".join(details))
        item.setToolTip(
            f"Downlink path loss: {dl_loss} dB\n"
            f"Uplink path loss: {ul_loss} dB\n"
            f"Path: {'on' if enabled else 'off'}\n"
            f"Uplink AWGN: {'on' if ul_awgn_enabled else 'off'}\n"
            f"Downlink AWGN: {'on' if dl_awgn_enabled else 'off'}"
        )

        if not enabled:
            item.setBackground(Qt.QColor(232, 232, 232))
            return
        path_loss = max(dl_loss, ul_loss)
        if path_loss <= PATH_LOSS_WARNING_DB:
            color_ratio = path_loss / PATH_LOSS_WARNING_DB
            start_color = (255, 255, 255)
            end_color = (237, 228, 213)
        else:
            color_ratio = (path_loss - PATH_LOSS_WARNING_DB) / (
                PATH_LOSS_RED_DB - PATH_LOSS_WARNING_DB
            )
            color_ratio = min(color_ratio, 1.0)
            start_color = (255, 226, 181)
            end_color = (214, 161, 161)
        color = [
            round(start + (end - start) * color_ratio)
            for start, end in zip(start_color, end_color)
        ]
        item.setBackground(Qt.QColor(*color))

    def update_reset_cell_button(self, tab_index):
        if 0 <= tab_index < len(CELL_CONFIGS):
            cell_number = CELL_CONFIGS[tab_index]["number"]
            self.reset_cell_button.setText(f"Reset Cell {cell_number} to Default")

    def reset_current_cell(self):
        cell_key = str(CELL_CONFIGS[self.cell_tabs.currentIndex()]["number"])

        def reset_cell(state):
            cell = state["cells"][cell_key]
            defaults = self.emulator.default_state["cells"][cell_key]
            cell.update({field: defaults[field] for field in CELL_FIELDS})
            for ue_key, path in cell["ues"].items():
                path.update({field: defaults["ues"][ue_key][field] for field in PATH_FIELDS})

        self.edit_scenario(reset_cell)

    def save_scenario(self, file_path=None):
        interactive = file_path is None
        if interactive:
            file_path, _ = Qt.QFileDialog.getSaveFileName(
                self,
                "Save ZeroMQ Channel Emulator Scenario",
                "zmq_channel_emulator_scenario.json",
                "JSON Files (*.json)",
            )
        if not file_path:
            return False
        if not str(file_path).lower().endswith(".json"):
            file_path = f"{file_path}.json"
        try:
            with open(file_path, "w", encoding="utf-8") as scenario_file:
                json.dump(self.emulator.scenario_state(), scenario_file, indent=2)
        except OSError as error:
            if interactive:
                Qt.QMessageBox.critical(self, "Save Scenario", str(error))
            return False
        return True

    def load_scenario(self, file_path=None):
        interactive = file_path is None
        if interactive:
            file_path, _ = Qt.QFileDialog.getOpenFileName(
                self, "Load ZeroMQ Channel Emulator Scenario", "", "JSON Files (*.json)"
            )
        if not file_path:
            return False
        try:
            with open(file_path, encoding="utf-8") as scenario_file:
                self.emulator.configure("scenario", json.load(scenario_file))
        except (OSError, ValueError, RecursionError) as error:
            if interactive:
                Qt.QMessageBox.critical(self, "Load Scenario", str(error))
            return False
        self.refresh_controls()
        return True

    def closeEvent(self, event):
        self.settings.setValue("geometry", self.saveGeometry())
        event.accept()


class ChannelControlHandler(BaseHTTPRequestHandler):
    def setup(self):
        self.request.settimeout(5)
        super().setup()

    def log_message(self, format, *args):
        pass

    def reply(self, status, data):
        body = json.dumps(data).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def check_host(self):
        if self.headers.defects:
            self.reply(400, {"error": "Malformed HTTP headers"})
            return False
        hosts = self.headers.get_all("Host", [])
        if len(hosts) != 1:
            self.reply(400, {"error": "Expected one Host header"})
            return False
        host, separator, port = hosts[0].strip(" \t").lower().partition(":")
        if separator and (not re.fullmatch(r"[0-9]{1,5}", port) or not 1 <= int(port) <= 65535):
            self.reply(400, {"error": "Invalid port in Host header"})
            return False
        address = self.connection.getsockname()[0]
        if host == address or (address.startswith("127.") and host in ("localhost", "127.0.0.1")):
            return True
        self.reply(400, {"error": "Use the server's IPv4 address or localhost for a loopback connection"})
        return False

    @staticmethod
    def json_object(pairs):
        data = dict(pairs)
        if len(data) != len(pairs):
            raise ValueError("Duplicate JSON keys")
        return data

    def do_GET(self):
        if not self.check_host():
            return
        if self.path == "/state":
            self.reply(200, self.server.emulator.scenario_state())
        else:
            self.reply(404, {"error": "Unknown endpoint"})

    def do_POST(self):
        if not self.check_host():
            return
        action = self.path[1:]
        if action not in ("general", "cell", "path", "ue", "scenario", "reset"):
            self.reply(404, {"error": "Unknown endpoint"})
            return
        if len(self.headers.get_all("Content-Type", [])) != 1 or self.headers.get_content_type() != "application/json":
            self.reply(415, {"error": "Use one Content-Type: application/json header"})
            return
        if self.headers.get("Transfer-Encoding") is not None:
            self.reply(400, {"error": "Transfer-Encoding is not supported"})
            return
        try:
            lengths = self.headers.get_all("Content-Length", [])
            if len(lengths) != 1 or not re.fullmatch(r"[0-9]+", lengths[0].strip(" \t")):
                raise ValueError("Expected one numeric Content-Length header")
            length = int(lengths[0])
            if not 0 < length <= 1048576:
                raise ValueError("Expected a JSON body of at most 1 MiB")
            body = self.rfile.read(length)
            if len(body) != length:
                raise ValueError("Incomplete JSON body")
            state = self.server.emulator.configure(action, json.loads(body, object_pairs_hook=self.json_object))
        except (ValueError, RecursionError) as error:
            self.reply(400, {"error": str(error)})
            return
        if self.server.configuration_changed is not None:
            self.server.configuration_changed.emit()
        self.reply(200, state)


class ChannelControlServer(HTTPServer):
    def __init__(self, address, emulator, configuration_changed):
        super().__init__(address, ChannelControlHandler)
        self.emulator = emulator
        self.configuration_changed = configuration_changed
        self.request_lock = Lock()
        self.active_request = None
        self.stopping = False

    def process_request(self, request, client_address):
        with self.request_lock:
            if self.stopping:
                self.shutdown_request(request)
                return
            self.active_request = request
        try:
            super().process_request(request, client_address)
        finally:
            with self.request_lock:
                self.active_request = None

    def handle_error(self, request, client_address):
        if not self.stopping or not isinstance(sys.exc_info()[1], OSError):
            super().handle_error(request, client_address)

    def stop(self):
        # Interrupt a request waiting for more data before joining the server thread
        with self.request_lock:
            self.stopping = True
            if self.active_request is not None:
                try:
                    self.active_request.shutdown(SHUT_RDWR)
                except OSError:
                    pass
        self.shutdown()
        self.server_close()


class ChannelHttpControl:
    def __init__(self, emulator, bind_address, port):
        self.emulator = emulator
        self.bind_address = bind_address
        self.port = port
        self.address = f"{bind_address}:{port}"
        self.server = None
        self.thread = None

    def start(self, configuration_changed=None):
        if self.server is not None:
            return
        server = ChannelControlServer((str(self.bind_address), self.port), self.emulator, configuration_changed)
        thread = Thread(target=server.serve_forever, kwargs={"poll_interval": 0.25})
        try:
            thread.start()
        except RuntimeError:
            server.server_close()
            raise
        self.server = server
        self.thread = thread
        if not self.bind_address.is_loopback:
            print("Use HTTP control only on trusted testbed networks.", flush=True)
        print(f"ZeroMQ Channel Emulator HTTP: http://{self.address}", flush=True)

    def stop(self):
        if self.server is not None:
            self.server.stop()
            self.thread.join()
            self.server = None
            self.thread = None


def main():
    parser = argparse.ArgumentParser(description="NIST ZeroMQ Channel Emulator")
    parser.add_argument("--gui", nargs="?", const="true", default="false", choices=("true", "false"), help="Open the graphical interface")
    parser.add_argument("--http-bind", type=IPv4Address, default=os.environ.get("ZMQ_CHANNEL_EMULATOR_HTTP_BIND") or "127.0.0.1")
    parser.add_argument("--http-port", type=int, default=os.environ.get("ZMQ_CHANNEL_EMULATOR_HTTP_PORT") or "49161")
    args = parser.parse_args()
    gui = args.gui == "true"
    if not 1 <= args.http_port <= 65535:
        parser.error("--http-port must be between 1 and 65535")
    if any(args.http_port in (config["rx_port"], config["tx_port"]) for config in CELL_CONFIGS + UE_CONFIGS):
        parser.error("--http-port conflicts with a configured ZeroMQ port")
    emulator = zmq_channel_emulator()
    http_control = ChannelHttpControl(emulator, args.http_bind, args.http_port)
    stopped = Event()
    if gui:
        from gnuradio import qtgui

        app = Qt.QApplication([sys.argv[0]])
        qtgui.util.check_set_qss()
        window = ChannelEmulatorWindow(emulator, http_control)
        # Let Python handle signals while Qt waits for events
        timer = QtCore.QTimer()
        timer.timeout.connect(lambda: None)
        timer.start(250)

    def stop(sig, frame):
        if gui:
            app.quit()
        else:
            stopped.set()

    signal.signal(signal.SIGINT, stop)
    signal.signal(signal.SIGTERM, stop)
    emulator.start()
    try:
        try:
            http_control.start(window.configuration_changed if gui else None)
        except (OSError, RuntimeError) as error:
            if not gui:
                parser.exit(1, f"ERROR: Unable to start HTTP control: {error}\n")
            print(f"ZeroMQ Channel Emulator HTTP control disabled: {error}", flush=True)
            QtCore.QTimer.singleShot(0, lambda message=str(error): Qt.QMessageBox.warning(
                window, "HTTP Control", f"Unable to start HTTP control: {message}"
            ))
        if gui:
            window.show()
            QtCore.QTimer.singleShot(0, window.fit_to_screen)
            app.exec_()
        else:
            stopped.wait()
    finally:
        http_control.stop()
        emulator.stop()
        emulator.wait()


if __name__ == "__main__":
    main()

EOF

sed -i "s/__SAMPLE_RATE_HZ__/$SAMPLE_RATE_HZ/" "$OUTPUT"
sed -i "s/__SLOW_DOWN_RATIO__/$SLOW_DOWN_RATIO/" "$OUTPUT"
chmod 755 "$OUTPUT"

echo "Generated ZeroMQ Channel Emulator: $OUTPUT"

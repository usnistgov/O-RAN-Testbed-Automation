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

APTVARS="NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive"
if ! command -v realpath &>/dev/null; then
    echo "Package \"coreutils\" not found, installing..."
    sudo env $APTVARS apt-get install -y coreutils
fi

echo "# Script: $(realpath "$0") $@"

SCRIPT_DIR=$(dirname "$(realpath "$0")")
PARENT_DIR=$(dirname "$SCRIPT_DIR")
cd "$PARENT_DIR"

if ! command -v clang-format-20 >/dev/null 2>&1; then
    echo "Installing clang-format-20..."

    wget -q https://apt.llvm.org/llvm.sh
    chmod +x llvm.sh
    sudo ./llvm.sh 20
    rm -f llvm.sh

    sudo apt-get update -y
    sudo apt-get install -y clang-format-20
fi

cat <<EOF >.clang-format
Language: C
AccessModifierOffset: -2
AlwaysBreakTemplateDeclarations: Yes
AllowShortIfStatementsOnASingleLine: Never
AllowShortFunctionsOnASingleLine: None
BreakBeforeBraces: Attach
BreakAfterAttributes: Leave
ColumnLimit: 120
IncludeBlocks: Merge
IndentWidth: 2
MaxEmptyLinesToKeep: 1
SortIncludes: true
SortUsingDeclarations: true
UseCRLF: false
UseTab: Never
EOF

FILES=(
    "flexric/examples/xApp/c/monitor/xapp_kpm_moni.c"
    "flexric/examples/xApp/c/monitor/xapp_kpm_moni_write_to_csv.c"
    "flexric/examples/xApp/c/monitor/xapp_kpm_moni_write_to_influxdb.c"
    "flexric/examples/xApp/c/kpm_rc/xapp_kpm_rc.c"
    "flexric/examples/xApp/c/handover/xapp_handover_trigger.c"
    "flexric/examples/xApp/c/metrics_factory.c"
    "flexric/examples/xApp/c/metrics_factory_test.c"
)

for FILE in "${FILES[@]}"; do
    if [ -f "$FILE" ]; then
        echo "Formatting $FILE..."
        clang-format-20 -style=file -i "$FILE"
    else
        echo "WARNING: File not found: $FILE"
    fi
done

echo "Successfully formatted code files. To also update the patch files of O-RAN-Testbed-Automation, run ./additional_scripts/apply_changes_to_patch_files.sh"

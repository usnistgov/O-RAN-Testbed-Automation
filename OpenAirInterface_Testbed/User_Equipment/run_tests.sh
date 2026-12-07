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

JOBS=$(nproc)

# Script directory from the called path, including symlinks
SCRIPT_DIR="$(cd "$(dirname "$0")" >/dev/null 2>&1 && pwd)"
cd "$SCRIPT_DIR"

if [ ! -f "openairinterface5g/CMakeLists.txt" ]; then
    echo "ERROR: OpenAirInterface source directory not found. Run full_install.sh first." >&2
    exit 1
fi

APTVARS="NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive"
for PACKAGE in libgtest-dev libbenchmark-dev; do
    if ! dpkg -s "$PACKAGE" 2>/dev/null | grep -q '^Status: install ok installed$'; then
        sudo env $APTVARS apt-get install -y "$PACKAGE"
    fi
done

CMAKE_FLAGS="-DENABLE_TESTS=ON"
if pkg-config --exists libzmq; then
    CMAKE_FLAGS="$CMAKE_FLAGS -DOAI_ZMQ=ON"
else
    CMAKE_FLAGS="$CMAKE_FLAGS -DOAI_ZMQ=OFF"
fi

echo "Configuring OpenAirInterface tests..."
cmake -S openairinterface5g -B openairinterface5g/cmake_targets/test_build/build $CMAKE_FLAGS

echo "Building OpenAirInterface tests..."
cmake --build openairinterface5g/cmake_targets/test_build/build --target tests -j"$JOBS"

echo "Running OpenAirInterface tests..."
cd openairinterface5g/cmake_targets/test_build/build
ctest -j"$JOBS" --output-on-failure --no-tests=error

echo "Successfully passed all OpenAirInterface tests."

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

# Enable and verify AMD64 container execution for O-RAN SC on ARM64

echo "# Script: $(realpath "$0") $@"

# Exit immediately if a command fails
set -e

case "$(uname -m)" in
aarch64 | arm64) ;;
*) exit 0 ;;
esac

BUILDER_IMAGE="nexus3.o-ran-sc.org:10002/o-ran-sc/bldr-ubuntu22-c-go:1.0.0"
if ! docker info >/dev/null; then
    echo "ERROR: Docker must be running and accessible before configuring AMD64 emulation." >&2
    exit 1
fi
if ! docker image inspect "$BUILDER_IMAGE" >/dev/null 2>&1; then
    if ! docker pull --platform linux/amd64 "$BUILDER_IMAGE"; then
        echo "ERROR: Could not download the O-RAN SC AMD64 builder image." >&2
        exit 1
    fi
fi

verify_amd64() {
    local arch container status=0 interpreter version
    if [ ! -r /proc/sys/fs/binfmt_misc/qemu-x86_64 ]; then
        return 1
    fi
    if ! interpreter=$(sed -n 's/^interpreter //p' /proc/sys/fs/binfmt_misc/qemu-x86_64); then
        return 1
    fi
    if [ ! -x "$interpreter" ]; then
        return 1
    fi
    if ! version=$("$interpreter" --version | awk 'NR == 1 {print $3}'); then
        return 1
    fi
    if ! dpkg --compare-versions "$version" ge 9.2.2; then
        return 1
    fi
    if ! container=$(docker create --ulimit core=0 --platform linux/amd64 -e QEMU_GUEST_BASE=0x800000000000 --entrypoint /bin/sh "$BUILDER_IMAGE" -ec 'cat /proc/self/maps >/dev/null; uname -m'); then
        return 1
    fi
    if ! arch=$(timeout -k 2 10 docker start -a "$container"); then
        status=1
    fi
    if ! docker rm -f "$container" >/dev/null; then
        return 1
    fi
    if [ "$status" -ne 0 ]; then
        return 1
    fi
    if [ "$arch" != "x86_64" ]; then
        return 1
    fi
    return 0
}

if verify_amd64; then
    echo "AMD64 builder execution verified (x86_64). Reusing existing emulation..."
    exit 0
fi

echo "Configuring AMD64 emulation for O-RAN SC builder..."
missing_packages=()
for package in qemu-user-static binfmt-support; do
    if [[ "$(dpkg-query -W -f='${Status}' "$package" 2>/dev/null)" != 'install ok installed' ]]; then
        missing_packages+=("$package")
    fi
done
if ((${#missing_packages[@]})); then
    if ! sudo env NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 DEBIAN_FRONTEND=noninteractive apt-get install -y "${missing_packages[@]}"; then
        echo "System emulation packages unavailable (${missing_packages[*]}). Trying Docker registration..." >&2
    fi
fi

if command -v update-binfmts &>/dev/null; then
    if ! sudo update-binfmts --enable qemu-x86_64; then
        echo "System QEMU registration could not be enabled. Trying Docker registration..." >&2
    fi
fi
if ! verify_amd64; then
    QEMU_DIR=$(mktemp -d)
    trap 'rm -rf "$QEMU_DIR"' EXIT
    QEMU_CONTAINER=$(docker create --platform linux/arm64 tonistiigi/binfmt:qemu-v9.2.2)
    docker cp "$QEMU_CONTAINER:/usr/bin/qemu-x86_64" "$QEMU_DIR/qemu-x86_64"
    docker rm "$QEMU_CONTAINER" >/dev/null
    sudo install -D -m 0755 "$QEMU_DIR/qemu-x86_64" /usr/local/libexec/o-ran-qemu-x86_64
    if [ -f /proc/sys/fs/binfmt_misc/qemu-x86_64 ]; then
        sudo cp -n /proc/sys/fs/binfmt_misc/qemu-x86_64 /var/backups/o-ran-qemu-x86_64.registration
    fi
    if [ -f /etc/binfmt.d/qemu-x86_64.conf ]; then
        sudo cp -n /etc/binfmt.d/qemu-x86_64.conf /var/backups/o-ran-qemu-x86_64.conf
    fi
    if [ -f /var/lib/binfmts/qemu-x86_64 ]; then
        sudo update-binfmts --disable qemu-x86_64
    fi
    # Register QEMU for AMD64 programs
    sudo mkdir -p /etc/binfmt.d
    printf '%s\n' ':qemu-x86_64:M::\x7f\x45\x4c\x46\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x3e\x00:\xff\xff\xff\xff\xff\xfe\xfe\xfc\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff:/usr/local/libexec/o-ran-qemu-x86_64:POF' | sudo tee /etc/binfmt.d/qemu-x86_64.conf >/dev/null
    sudo /usr/lib/systemd/systemd-binfmt /etc/binfmt.d/qemu-x86_64.conf
    if ! verify_amd64; then
        echo "ERROR: AMD64 builder execution fails after registration. Check QEMU/binfmt_misc support and Docker logs." >&2
        exit 1
    fi
fi
echo "Successfully verified AMD64 builder execution (x86_64)."

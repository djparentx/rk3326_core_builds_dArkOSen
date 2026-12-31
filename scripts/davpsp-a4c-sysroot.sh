#!/bin/bash

##################################################################
# Ubuntu 18.04 arm64 sysroot (glibc 2.27) for the Arkos4Clone    #
# builds of DavPSP, DavStation and DavCast. Ubuntu, no root:     #
#   bash scripts/davpsp-a4c-sysroot.sh <sysroot folder>          #
##################################################################

set -e -o pipefail

if [[ -z "$1" ]]; then
  echo "Usage: $0 <sysroot folder>"
  exit 1
fi
mkdir -p "$1"
S="$(cd "$1" && pwd)"

if [[ -f "$S/.complete" ]]; then
  echo "Sysroot already present: $S"
  exit 0
fi

W="$(mktemp -d)"
mkdir -p "$W/state/lists/partial" "$W/cache/archives/partial" "$W/etc"
touch "$W/state/status"

for suite in bionic bionic-updates bionic-security; do
  echo "deb [signed-by=/usr/share/keyrings/ubuntu-archive-keyring.gpg] http://ports.ubuntu.com/ubuntu-ports $suite main universe"
done > "$W/etc/sources.list"

cat > "$W/apt.conf" <<APT
Dir::State "$W/state";
Dir::State::status "$W/state/status";
Dir::Cache "$W/cache";
Dir::Etc "$W/etc";
APT::Architecture "arm64";
APT::Architectures { "arm64"; };
APT::Sandbox::User "root";
Debug::NoLocking "true";
APT

APT_CONFIG="$W/apt.conf" apt-get update
APT_CONFIG="$W/apt.conf" apt-get -y --download-only --no-install-recommends install \
  libc6-dev libstdc++-7-dev libgcc-7-dev \
  libdrm-dev libgbm-dev libegl1-mesa-dev libgles2-mesa-dev \
  libx11-dev libsm-dev libxext-dev libudev-dev libasound2-dev \
  libfreetype6-dev zlib1g-dev libcurl4-openssl-dev libdbus-1-dev libzip-dev

for deb in "$W"/cache/archives/*.deb; do
  dpkg-deb -x "$deb" "$S"
done

# absolute symlinks would point at the host: make them relative
find "$S" -type l -lname '/*' | while read -r link; do
  ln -snf "$(realpath -m --relative-to="$(dirname "$link")" "$S$(readlink "$link")")" "$link"
done

rm -rf "$W"
touch "$S/.complete"
echo "Sysroot ready: $S"

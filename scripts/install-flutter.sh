#!/bin/sh
# Installs the Flutter this app is built with, checked against its pinned
# sha256, and prints the folder to put first on PATH. The CI image ships an
# older Flutter whose TLS is not post-quantum. A Mac (Apple silicon) gets its
# own build of the same version.
#
#   scripts/install-flutter.sh [destination]    (default /opt/flutter-<version>)
set -eu
version=3.50.2
# From Flutter's releases_linux.json and releases_macos.json for this version.
linux_sha256=7a625ddf6a3370342e36e9a8b81092150f02455457ba81a17286e1ad0fd71462
mac_sha256=b68ccf5b6632f71ab0c8c7071e9e5017880933a311c164a51c7d03719f7d9578
destination=${1:-/opt/flutter-$version}
releases_url=https://storage.googleapis.com/flutter_infra_release/releases/stable

download() {
  curl -fsSL --retry 3 -o "$download_folder/$1" "$releases_url/$2" >&2
}

install_on_linux() {
  download flutter.tar.xz "linux/flutter_linux_${version}-stable.tar.xz"
  echo "$linux_sha256  $download_folder/flutter.tar.xz" | sha256sum -c - >&2
  mkdir -p "$destination"
  tar -xJf "$download_folder/flutter.tar.xz" -C "$destination" --strip-components=1
}

install_on_mac() {
  download flutter.zip "macos/flutter_macos_arm64_${version}-stable.zip"
  echo "$mac_sha256  $download_folder/flutter.zip" | shasum -a 256 -c - >&2
  unzip -q "$download_folder/flutter.zip" -d "$download_folder"
  mkdir -p "$(dirname "$destination")"
  mv "$download_folder/flutter" "$destination"
}

if [ ! -x "$destination/bin/flutter" ]; then
  download_folder=$(mktemp -d)
  if [ "$(uname)" = "Darwin" ]; then
    install_on_mac
  else
    install_on_linux
  fi
  rm -rf "$download_folder"
fi
echo "$destination/bin"

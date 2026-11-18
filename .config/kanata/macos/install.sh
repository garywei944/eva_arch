#!/bin/bash
# Install kanata on macOS as root LaunchDaemons: the Karabiner VirtualHID daemon, kanata itself,
# and the keyboard hotplug watcher. Run with sudo; rerun after approving the driver extension.
#   sudo ./install.sh [Karabiner-DriverKit-VirtualHIDDevice-6.2.0.pkg]
# kanata 1.12.0 supports only Karabiner driver v6.2.0; keep `brew pin kanata` until both move.
set -euo pipefail
cd "$(dirname "$0")"

[[ $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }
user=${SUDO_USER:?run with sudo from your own account}
home=$(dscl . -read "/Users/$user" NFSHomeDirectory | awk '{print $2}')
manager=/Applications/.Karabiner-VirtualHIDDevice-Manager.app/Contents/MacOS/Karabiner-VirtualHIDDevice-Manager

if [[ $# -ge 1 ]]; then
  installer -pkg "$1" -target /
fi
[[ -x $manager ]] || { echo "Karabiner driver not installed; pass the v6.2.0 .pkg" >&2; exit 1; }

if ! systemextensionsctl list | grep -q 'org.pqrs.Karabiner-DriverKit-VirtualHIDDevice.*\[activated enabled\]'; then
  sudo -u "$user" "$manager" activate || true
  echo "Approve the driver in System Settings > General > Login Items & Extensions > Driver Extensions,"
  echo "then rerun: sudo $0"
  exit 0
fi

install -d -o root -g wheel /usr/local/libexec /Library/Logs/Kanata
build=$(sudo -u "$user" mktemp -d)
sudo -u "$user" swiftc -O -o "$build/kanata-hotplug" kanata-hotplug.swift
install -m 755 -o root -g wheel "$build/kanata-hotplug" /usr/local/libexec/kanata-hotplug
rm -rf "$build"
rm -f /usr/local/libexec/kanata-hotplug.sh  # replaced by the event-driven binary

# Order matters: kanata needs the VirtualHID daemon, and the watcher restarts kanata.
for label in com.example.karabiner-vhiddaemon com.example.kanata com.example.kanata-hotplug; do
  plist="/Library/LaunchDaemons/$label.plist"
  sed "s#__HOME__#$home#g" "$label.plist" >"$plist"
  chown root:wheel "$plist"
  chmod 644 "$plist"
  plutil -lint "$plist" >/dev/null
  launchctl bootout "system/$label" 2>/dev/null || true
  launchctl bootstrap system "$plist"
  sleep 2
done

for label in com.example.karabiner-vhiddaemon com.example.kanata com.example.kanata-hotplug; do
  launchctl print "system/$label" | awk -v l="$label" '/^\t(state|runs|last exit code) =/ {sub(/^\t/, ""); print l ": " $0}'
done

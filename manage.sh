#!/bin/bash
# High Sierra only. Never changes SIP or reboots.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")"
live=/System/Library/Extensions/IOUSBHostFamily.kext
rel=Contents/PlugIns/AppleUSBXHCI.kext/Contents/MacOS/AppleUSBXHCI
base=e55a67af70dabd133c501de1d67067c1eefa923cce8db6a9bf9d81bfb5801858
patched=6b1b96e5f01b48372f56398c5d3f5ba163b6532393ff92784a013ab4e3584d9c

fail() { echo "$*" >&2; exit 1; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }
[ "$(sw_vers -buildVersion)" = 17G14042 ] || fail "Unsupported build"
[ -f "$live/$rel" ] && [ ! -L "$live/$rel" ] || fail "Unexpected driver path"
current=$(digest "$live/$rel")
case "$current" in
    "$base") echo "Original driver" ;;
    "$patched") echo "Patched AppleUSBXHCI driver for Renesas 1912:0015" ;;
    *) fail "Unknown driver hash" ;;
esac
case "${1:-check}" in
    check|install)
        [ "$(ioreg -rc AppleUSBXHCIPCI | grep -c 'class AppleUSBXHCIPCI')" = 1 ] || fail "Expected one AppleUSBXHCIPCI"
        ioreg -arlc IOPCIDevice -d 2 | /usr/bin/python -ES -c '
import sys, plistlib
devices = plistlib.readPlist(sys.stdin)
matches = [d for d in devices if d.get("IOName") == "pci1912,15" and
           any(c.get("CFBundleIdentifier") == "com.apple.driver.usb.AppleUSBXHCIPCI"
               for c in d.get("IORegistryEntryChildren", []))]
if len(matches) != 1:
    sys.exit("Expected a single active Renesas 1912:0015")
'
        csrutil status
        [ "${1:-check}" = install ] || exit 0
        [ "$current" = "$base" ] || fail "Already patched"
        ;;
    restore) [ "$current" = "$patched" ] || fail "Expected patched AppleUSBXHCI" ;;
    *) fail "Usage: $0 check | install /absolute/backup.kext | restore /absolute/backup.kext" ;;
esac
[ "$EUID" = 0 ] || fail "Administrator privileges required"
csrutil status | grep -q '^System Integrity Protection status: disabled\.$' || fail "SIP must be disabled"
[ "$#" = 2 ] && [[ "$2" = /* ]] || fail "Supply an absolute path to the original backup bundle"
backup=$2
[ "$(digest "$backup/$rel")" = "$base" ] || fail "Invalid backup"
codesign --verify --deep --strict "$backup"
work=$(mktemp -d /private/tmp/renesas-xhci.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
# Stage the verified copy before touching the installed driver.
cp "$backup/$rel" "$work/original"
[ "$(digest "$work/original")" = "$base" ] || fail "Backup copy failed"
replace_driver() {
    /usr/bin/install -o root -g wheel -m 755 "$1" "$live/$rel" || return 1
    [ "$(digest "$live/$rel")" = "$2" ] || return 1
    touch /System/Library/Extensions || return 1
    kextcache -i / || return 1
}
restore_original() {
    replace_driver "$work/original" "$base" || fail "Restore failed. Do not reboot."
    codesign --verify --deep --strict "$live" || fail "Signature check failed. Do not reboot."
    echo "Original restored"
}
if [ "$1" = restore ]; then
    restore_original
else
    diff -qr "$backup" "$live" || fail "Backup differs from installed bundle"
    /usr/bin/python -ES patch_xhci.py "$work/original" "$work/AppleUSBXHCI-patched.bin"
    [ "$(digest "$work/AppleUSBXHCI-patched.bin")" = "$patched" ] || fail "Invalid patched driver hash"
    if ! replace_driver "$work/AppleUSBXHCI-patched.bin" "$patched"; then
        echo "Installation failed. Attempting rollback." >&2
        restore_original
        exit 1
    fi
    echo "AppleUSBXHCI patch installed. Review cache output before restarting."
fi

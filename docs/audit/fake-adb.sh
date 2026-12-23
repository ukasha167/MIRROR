#!/bin/zsh
# Stands in front of the real adb to reproduce bad networks. Put it first on PATH as `adb`
# and start Mirror's binary from that shell.
#   BREAK=isolated  the phone's Wi-Fi address cannot be reached (guest Wi-Fi, office network)
#   BREAK=nousb     the cable is not plugged in
# Every call goes to $ADB_LOG with a timestamp.
REAL=${REAL_ADB:-/opt/homebrew/bin/adb}
print -r -- "$(date +%s) $*" >> "${ADB_LOG:-/tmp/mirror-adb.log}"
case "$BREAK:$1" in
  isolated:connect) print "failed to connect to $2"; exit 0 ;;
  isolated:mdns) print "List of discovered mdns services"; exit 0 ;;
  isolated:devices) "$REAL" "$@" | grep -vE '^(adb-|[0-9.]+:[0-9]+[[:space:]])'; exit 0 ;;
  nousb:devices) "$REAL" "$@" | grep -v ' usb:'; exit 0 ;;
esac
exec "$REAL" "$@"

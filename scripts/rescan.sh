#!/usr/bin/env bash
# Installed as /usr/local/lib/i8042-poll/rescan.sh. Runs as root after i8042_poll is loaded at boot.
# Re-initialises the keyboard and probes the touchpad, which failed at boot because no interrupts arrived.
# Never reconnects a touchpad that already has a driver (that can break SMBus/RMI4 touchpads).
for s in /sys/bus/serio/devices/serio*; do
  [ -e "$s/drvctl" ] || continue
  desc=$(cat "$s/description")
  drv=$(basename "$(readlink "$s/driver")" 2>/dev/null || true)
  case "$desc" in
    *KBD*) echo -n reconnect > "$s/drvctl" ;;
    *AUX*) [ -z "$drv" ] && echo -n rescan > "$s/drvctl" ;;
  esac
done
exit 0

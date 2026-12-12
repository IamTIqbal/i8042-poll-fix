#!/usr/bin/env bash
# Diagnose whether this laptop has the "i8042 interrupts never arrive" problem. No root needed.
# Press some keys on the BUILT-IN keyboard and touch the touchpad before running it.
set -u
irqsum() { awk -v irq="$1:" '$1==irq {s=0; for(i=2;i<=NF;i++) if($i ~ /^[0-9]+$/) s+=$i; print s}' /proc/interrupts; }

echo "Kernel: $(uname -r)"
echo "Model:  $(cat /sys/class/dmi/id/sys_vendor 2>/dev/null) $(cat /sys/class/dmi/id/product_name 2>/dev/null) (board: $(cat /sys/class/dmi/id/board_vendor 2>/dev/null) $(cat /sys/class/dmi/id/board_name 2>/dev/null), BIOS $(cat /sys/class/dmi/id/bios_version 2>/dev/null | xargs))"
echo

if [ ! -d /sys/bus/serio/devices/serio0 ]; then
  echo "RESULT: no i8042 (PS/2) controller ports found. This fix is not for this machine"
  echo "        (your keyboard/touchpad are probably I2C-HID or USB)."
  exit 2
fi

K=$(irqsum 1); T=$(irqsum 12)
echo "IRQ 1  (keyboard) interrupts: ${K:-not registered}"
echo "IRQ 12 (touchpad) interrupts: ${T:-not registered}"
for s in /sys/bus/serio/devices/serio*; do
  echo "$(basename "$s"): $(cat "$s/description")  driver=$(basename "$(readlink "$s/driver")" 2>/dev/null)"
done
echo

POLL=no; lsmod | grep -q '^i8042_poll ' && POLL=yes
echo "i8042_poll loaded: $POLL"
echo

if [ "$POLL" = yes ]; then
  echo "RESULT: the workaround is active. 0 interrupts is expected while it runs."
  readlink /sys/bus/serio/devices/serio0/driver >/dev/null && echo "  OK: keyboard driver attached" || echo "  PROBLEM: keyboard has no driver"
  aux=$(grep -l AUX /sys/bus/serio/devices/serio*/description 2>/dev/null | head -1)
  if [ -n "$aux" ]; then
    readlink "$(dirname "$aux")/driver" >/dev/null && echo "  OK: touchpad driver attached" || echo "  PROBLEM: touchpad has no driver"
  fi
elif [ "${K:-0}" = 0 ] && [ "${T:-0}" = 0 ]; then
  echo "RESULT: MATCH. The PS/2 controller exists but has received no interrupts."
  echo "        If you pressed built-in keys before running this, this fix should help:"
  echo "        sudo ./scripts/install.sh"
else
  echo "RESULT: NO MATCH. Interrupts ARE arriving, so your problem is something else."
  echo "        Try the usual kernel options first (i8042.nomux=1 i8042.reset=1 ...)."
  exit 1
fi

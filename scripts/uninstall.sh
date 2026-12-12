#!/usr/bin/env bash
# Remove everything install.sh added.   sudo ./scripts/uninstall.sh
set -uo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Run with sudo"; exit 1; }
systemctl disable --now i8042-poll.service 2>/dev/null
rm -f /etc/systemd/system/i8042-poll.service
rm -rf /usr/local/lib/i8042-poll
systemctl daemon-reload
modprobe -r i8042_poll 2>/dev/null
for v in $(dkms status 2>/dev/null | sed -n 's#^i8042-poll/\([^,:]*\).*#\1#p' | sort -u); do
  dkms remove "i8042-poll/$v" --all
  rm -rf "/usr/src/i8042-poll-$v"
done
if [ -f /etc/modprobe.d/i8042-poll-psmouse.conf ]; then
  rm -f /etc/modprobe.d/i8042-poll-psmouse.conf
  if command -v update-initramfs >/dev/null; then update-initramfs -u >/dev/null 2>&1
  elif command -v dracut >/dev/null; then dracut -f >/dev/null 2>&1
  elif command -v mkinitcpio >/dev/null; then mkinitcpio -P >/dev/null 2>&1
  fi
fi
echo "Removed. Reboot to return to the original state."

#!/usr/bin/env bash
# Install the i8042 polling workaround.
#   sudo ./scripts/install.sh [--force] [--keep-smbus]
#     --force       install even if check.sh does not detect the problem
#     --keep-smbus  do NOT force the Synaptics touchpad into PS/2 mode
# Undo: sudo ./scripts/uninstall.sh
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Run with sudo"; exit 1; }

FORCE=0; KEEP_SMBUS=0
for a in "$@"; do
  case "$a" in
    --force) FORCE=1 ;;
    --keep-smbus) KEEP_SMBUS=1 ;;
    *) echo "Unknown option: $a"; exit 1 ;;
  esac
done

HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
ROOT="$(dirname "$HERE")"
VER=$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' "$ROOT/module/dkms.conf")
SRC="/usr/src/i8042-poll-$VER"

if [ "$FORCE" = 0 ] && ! "$HERE/check.sh" >/dev/null 2>&1; then
  "$HERE/check.sh" || true
  echo; echo "Not installing: the problem was not detected. Use --force to install anyway."
  exit 1
fi

command -v dkms >/dev/null || { echo "dkms is missing. Debian/Ubuntu/Mint: sudo apt install dkms build-essential linux-headers-\$(uname -r)"; exit 1; }
[ -d "/lib/modules/$(uname -r)/build" ] || { echo "Kernel headers missing. Debian/Ubuntu/Mint: sudo apt install linux-headers-\$(uname -r)"; exit 1; }

if command -v mokutil >/dev/null && mokutil --sb-state 2>/dev/null | grep -q "SecureBoot enabled"; then
  echo "NOTE: Secure Boot is ON. The module must be signed with a key enrolled in MOK."
  echo "      On Ubuntu/Mint DKMS signs it automatically; if the key is not enrolled yet you will be"
  echo "      asked for a one-time password and must confirm 'Enroll MOK' on the next reboot."
fi

echo "== Building and installing the DKMS module (i8042-poll/$VER)"
dkms remove "i8042-poll/$VER" --all >/dev/null 2>&1 || true
rm -rf "$SRC"; mkdir -p "$SRC"
cp "$ROOT/module/"{i8042_poll.c,Makefile,dkms.conf} "$SRC/"
dkms add "i8042-poll/$VER"
# Build for every installed kernel that has headers, not only the running one,
# so the keyboard/touchpad still work if an older kernel is picked at boot.
for k in /lib/modules/*; do
  kv=$(basename "$k")
  if [ -d "$k/build" ]; then
    dkms install "i8042-poll/$VER" -k "$kv" || echo "WARNING: build failed for kernel $kv"
  else
    echo "NOTE: no headers for kernel $kv, skipped (install linux-headers-$kv and re-run to cover it)"
  fi
done

echo "== Installing boot service"
install -D -m 755 "$HERE/rescan.sh" /usr/local/lib/i8042-poll/rescan.sh
cat > /etc/systemd/system/i8042-poll.service <<'UNIT'
[Unit]
Description=Poll the i8042 controller (keyboard/touchpad interrupts never arrive)
After=systemd-modules-load.service
Before=display-manager.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/sbin/modprobe i8042_poll
ExecStart=/usr/local/lib/i8042-poll/rescan.sh
ExecStop=/sbin/modprobe -r i8042_poll

[Install]
WantedBy=multi-user.target
UNIT

if [ "$KEEP_SMBUS" = 0 ]; then
  echo "== Keeping Synaptics touchpads in PS/2 mode (psmouse synaptics_intertouch=0)"
  cat > /etc/modprobe.d/i8042-poll-psmouse.conf <<'CONF'
# Installed by i8042-poll-fix: the SMBus/RMI4 hand-off can fail when i8042 IRQs never arrive.
options psmouse synaptics_intertouch=0
CONF
  if lsmod | grep -q '^psmouse '; then
    modprobe -r psmouse 2>/dev/null || true
    modprobe -r rmi_smbus 2>/dev/null || true
  fi
  modprobe psmouse 2>/dev/null || true
  if command -v update-initramfs >/dev/null; then update-initramfs -u >/dev/null 2>&1 || true
  elif command -v dracut >/dev/null; then dracut -f >/dev/null 2>&1 || true
  elif command -v mkinitcpio >/dev/null; then mkinitcpio -P >/dev/null 2>&1 || true
  fi
fi

systemctl daemon-reload
systemctl enable i8042-poll.service
systemctl restart i8042-poll.service
sleep 2
echo
"$HERE/check.sh" | tail -4
echo
echo "Installed. Try the built-in keyboard and touchpad now; it also starts on every boot."
echo "Tip: tap-to-click is off by default on Linux. Turn it on in your desktop's touchpad settings."

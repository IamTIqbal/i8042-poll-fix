# i8042-poll-fix

Fix for laptops where the **built-in keyboard and touchpad work in the BIOS but not in Linux**, while a USB keyboard and mouse work fine.

On these machines the PS/2 controller (i8042) and the devices behind it are fine, but the firmware/embedded controller never delivers their interrupts (IRQ 1 and IRQ 12). Linux waits for interrupts that never come, so it never reads a key press. The BIOS isn't affected because it polls the controller.

This repo adds a small kernel module that polls the controller every 1 ms and passes the data to the normal Linux keyboard and touchpad drivers. Everything else (key maps, touchpad gestures, suspend) is handled by the standard drivers.

> **Linux only.** This was found and tested on Linux. It does nothing for Windows.

## Do I have this problem?

Typical signs:

- Built-in keyboard and touchpad work in BIOS setup, but not once Linux starts
- `i8042.nomux=1`, `i8042.reset=1`, `i8042.nopnp=1`, `i8042.dumbkbd=1` and `noapic` don't help
- `dmesg` shows:
  ```
  atkbd serio0: Failed to deactivate keyboard on isa0060/serio0
  atkbd serio0: Failed to enable keyboard on isa0060/serio0
  atkbd serio0: Spurious ACK on isa0060/serio0. Some program might be trying to access hardware directly.
  ```
- `grep i8042 /proc/interrupts` shows **0** on both lines, even after pressing keys

Check it with the script (no root needed). Use a USB keyboard, **press some keys on the built-in keyboard and touch the touchpad first**, then run:

```bash
git clone https://github.com/IamTIqbal/i8042-poll-fix.git
cd i8042-poll-fix
./scripts/check.sh
```

- `RESULT: MATCH`: this fix should help.
- `RESULT: NO MATCH`: interrupts are arriving, so the problem is something else and this module won't help.

## Install

Needs `dkms`, a compiler and the kernel headers. On Debian/Ubuntu/Linux Mint:

```bash
sudo apt install dkms build-essential linux-headers-$(uname -r)
sudo ./scripts/install.sh
```

It works immediately, with no reboot. It then:

- builds and installs the `i8042_poll` module with DKMS for **every installed kernel that has headers**
  (new kernels are built automatically when they are installed)
- adds `i8042-poll.service`, which loads the module at boot and re-probes the keyboard and touchpad
- sets `options psmouse synaptics_intertouch=0`, which keeps Synaptics touchpads in PS/2 mode, because the
  SMBus/RMI4 hand-off failed on the tested laptop (`rmi4_physical: Failed to read irqs, code=-6`).
  Use `--keep-smbus` to skip this.

Options: `--force` installs even if `check.sh` doesn't detect the problem.

**Tap-to-click** is off by default on Linux. If tapping doesn't click, turn it on in your desktop's touchpad settings.

### Secure Boot

With Secure Boot on, the module must be signed. On Ubuntu/Mint, DKMS signs it with the machine's MOK key. If that key isn't enrolled yet, you'll be asked to set a one-time password, and on the next reboot you must choose **Enroll MOK** in the blue screen and enter it.

## Uninstall

```bash
sudo ./scripts/uninstall.sh
```

Then reboot.

## Tested on

| Laptop | Board / platform | BIOS | Distro / kernel | Result |
|---|---|---|---|---|
| WALTON WPRX4N50BL | Clevo-based, Intel Gemini Lake (Celeron/Pentium Silver), Synaptics TM3175 touchpad | Insyde 1.07.11TWM | Linux Mint 22.3, kernels 6.14 and 7.0 | ✅ keyboard + touchpad |

If it works (or doesn't) on your laptop, please open an issue with the output of `./scripts/check.sh` so the table can grow.

## How it works

- `module/i8042_poll.c` starts a 1 ms high-resolution timer.
- Each tick it reads the i8042 status port (`0x64`). If a byte is waiting, it calls the kernel's own `i8042_interrupt()` handler, the same call the i8042 driver makes itself when a port is opened.
- `i8042_interrupt()` isn't exported, so the module looks it up with `kallsyms_lookup_name()`, found through a kprobe. This needs `CONFIG_KPROBES` and doesn't work under `lockdown=confidentiality`.
- CPU cost: one I/O port read per millisecond.

This is a **workaround**, not a proper kernel fix. The real fix would be a polling quirk in the kernel's i8042 driver for affected models. That idea was proposed in 2023 ("Input: i8042 - Add quirk for polling the KBD port") but never merged. If you have an affected laptop, reporting it to the linux-input mailing list with your `check.sh` output helps make that happen.

Module parameter: `interval_us` (default 1000, minimum 250).

## Things that were ruled out on the tested laptop

| Tried | Result |
|---|---|
| `i8042.nomux=1 i8042.reset=1` (+ `nopnp`, `noloop`, `dumbkbd`) | no change, IRQ count stays 0 |
| `noapic` (legacy PIC instead of IO-APIC) | no change |
| ACPI tables | IRQ 1/12 declared normally (Edge, ActiveHigh) |
| LPC serial-IRQ register (`setpci -s 00:1f.0 64.b`) | enabled, continuous mode (`0xd0`) |
| Older kernel (6.14) | same problem |
| `i8042.debug=1` | controller passes self-test, devices reply (`fa`), but replies are only seen when the driver reads the port by hand |

## License

GPL-2.0-only. See [LICENSE](LICENSE).

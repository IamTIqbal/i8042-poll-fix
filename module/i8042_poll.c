// SPDX-License-Identifier: GPL-2.0-only
/*
 * i8042_poll - poll the i8042 (PS/2) controller on laptops whose firmware/EC
 * never delivers IRQ 1 (keyboard) and IRQ 12 (touchpad).
 *
 * Symptom: built-in keyboard and touchpad work in the BIOS but not in Linux,
 * /proc/interrupts shows 0 for both i8042 lines, and dmesg has
 * "atkbd serio0: Failed to deactivate keyboard" + "Spurious ACK".
 * The controller and devices work; only the interrupt never arrives.
 *
 * Every interval_us this module checks the controller status register and,
 * when a byte is waiting, calls the kernel's own i8042 interrupt handler the
 * same way the i8042 driver itself does ("i8042_interrupt(0, NULL)").
 * The idea follows the 2023 patch "Input: i8042 - Add quirk for polling the
 * KBD port" (Friedrich Vock), which was never merged.
 *
 * Copyright (C) 2026 i8042-poll-fix contributors
 */
#include <linux/module.h>
#include <linux/version.h>
#include <linux/kprobes.h>
#include <linux/hrtimer.h>
#include <linux/interrupt.h>
#include <linux/io.h>

#define I8042_STATUS_PORT	0x64
#define I8042_STR_OBF		0x01
#define MAX_BYTES_PER_TICK	16

static unsigned int interval_us = 1000;
module_param(interval_us, uint, 0444);
MODULE_PARM_DESC(interval_us, "Polling interval in microseconds (default 1000, min 250)");

typedef irqreturn_t (*i8042_irq_t)(int, void *);
typedef unsigned long (*kln_t)(const char *);

static i8042_irq_t i8042_irq_fn;
static struct hrtimer poll_timer;
static ktime_t poll_period;

static enum hrtimer_restart poll_fn(struct hrtimer *t)
{
	int n = 0;

	while (n++ < MAX_BYTES_PER_TICK &&
	       (inb(I8042_STATUS_PORT) & I8042_STR_OBF))
		if (i8042_irq_fn(0, NULL) != IRQ_HANDLED)
			break;

	hrtimer_forward_now(t, poll_period);
	return HRTIMER_RESTART;
}

/*
 * kallsyms_lookup_name() is not exported since 5.7; find it with a kprobe.
 * With IBT the kprobe address skips the 4-byte ENDBR64; step back onto it so
 * the indirect call lands on a valid target.
 */
static kln_t find_kallsyms_lookup_name(void)
{
	struct kprobe kp = { .symbol_name = "kallsyms_lookup_name" };
	unsigned long addr;

	if (register_kprobe(&kp) < 0)
		return NULL;
	addr = (unsigned long)kp.addr;
	unregister_kprobe(&kp);

#ifdef CONFIG_X86_KERNEL_IBT
	if (*(u32 *)(addr - 4) == 0xfa1e0ff3)	/* endbr64 */
		addr -= 4;
#endif
	return (kln_t)addr;
}

static int __init i8042_poll_init(void)
{
	kln_t kln = find_kallsyms_lookup_name();

	if (!kln) {
		pr_err("i8042_poll: cannot resolve kallsyms_lookup_name (kprobes disabled or locked down?)\n");
		return -ENOENT;
	}
	i8042_irq_fn = (i8042_irq_t)kln("i8042_interrupt");
	if (!i8042_irq_fn) {
		pr_err("i8042_poll: i8042_interrupt not found (is the i8042 driver built in / loaded?)\n");
		return -ENOENT;
	}

	if (interval_us < 250)
		interval_us = 250;
	poll_period = ns_to_ktime((u64)interval_us * NSEC_PER_USEC);

#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 13, 0)
	hrtimer_setup(&poll_timer, poll_fn, CLOCK_MONOTONIC, HRTIMER_MODE_REL);
#else
	hrtimer_init(&poll_timer, CLOCK_MONOTONIC, HRTIMER_MODE_REL);
	poll_timer.function = poll_fn;
#endif
	hrtimer_start(&poll_timer, poll_period, HRTIMER_MODE_REL);
	pr_info("i8042_poll: polling i8042 every %u us\n", interval_us);
	return 0;
}

static void __exit i8042_poll_exit(void)
{
	hrtimer_cancel(&poll_timer);
	pr_info("i8042_poll: stopped\n");
}

module_init(i8042_poll_init);
module_exit(i8042_poll_exit);
MODULE_LICENSE("GPL");
MODULE_VERSION("1.0.0");
MODULE_DESCRIPTION("Poll the i8042 controller when keyboard/touchpad IRQs never arrive");

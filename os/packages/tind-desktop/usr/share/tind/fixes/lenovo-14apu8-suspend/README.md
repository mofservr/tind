# Lenovo Yoga Slim 7 14APU8: wakes up right after going to sleep

Fix id: `lenovo-14apu8-suspend`. Applies to the Lenovo Yoga Slim 7 14APU8, machine type 83AA (sold in China as the Yoga Air 14s APU8).

## The problem

You close the lid or choose Suspend. The screen goes dark, and about 2 seconds later the laptop is awake again. It never really sleeps, so in a bag it stays warm and drains the battery.

This is a bug in Lenovo's BIOS, not in Tind or Linux. Every Linux distribution shows it on this model.

## Check if you have it

```
cat /sys/power/suspend_stats/last_hw_sleep
```

Run this right after a suspend attempt. `0` means the laptop never reached real sleep. A large number is the time it spent there, in microseconds.

## Fix it

1. Turn Secure Boot off in the BIOS setup, the same way as when you installed Tind. Linux only loads a changed BIOS table when Secure Boot is off.
2. Run:

   ```
   sudo tind-fix apply lenovo-14apu8-suspend
   ```

3. Restart the computer.
4. Check it:

   ```
   tind-fix status lenovo-14apu8-suspend
   ```

   Then suspend for a couple of minutes, wake the laptop and run the `last_hw_sleep` command again. The number should now be above 0.

## Undo it

```
sudo tind-fix remove lenovo-14apu8-suspend
```

Then restart.

## After a BIOS update

The fix replaces one BIOS table with a corrected copy, so it must be redone after every BIOS update. `tind-fix status` warns you when the BIOS version has changed. Then:

1. Run `sudo tind-fix remove lenovo-14apu8-suspend`, then restart.
2. Run `sudo tind-fix apply lenovo-14apu8-suspend`, then restart.

If Lenovo has fixed the bug in the new BIOS, step 2 says so and changes nothing.

## For AI assistants and maintainers

**Cause.** The BIOS table `SSDT "LENOVO" "UPEP"` (OEM revision 1 on BIOS M6CN44WW) defines `\_SB.PEP._DSM`. For the Microsoft Modern Standby UUID `11e00d56-ce64-47ce-837b-1f898f9aa461`, function 7 (Modern Standby entry) contains:

```
Case (0x07)
{
    M000 (0x3E07)
    \_SB.PCI0.LPC0.EC0.ECMO = 0x01
    Notify (\_SB.PCI0.GPP8.NVME, 0x02) // Device Wake
    Return (0x00)
}
```

When Linux enters s2idle, it calls this function, and the firmware sends a Device Wake to the NVMe drive. The system wakes at once.

Symptoms in the logs:

- `amd_pmc: Last suspend didn't reach deepest state`
- with `pm_debug_messages`: `ACPI: PM: Wakeup unrelated to ACPI SCI`
- `last_hw_sleep` is 0
- the ACPI wakeup source for `\_SB.PCI0.GPP8.NVME` counts one event per attempt

**Upstream.** [drm/amd issue 2812](https://gitlab.freedesktop.org/drm/amd/-/work_items/2812). AMD's developer closed it in January 2024 as a BIOS bug: the kernel-side fixes are in mainline, and the rest needs a BIOS fix or a custom SSDT. Removing this line was proven on BIOS M6CN44WW with kernel 7.3.4 in December 2026.

**What `apply` does.** It changes nothing unless every check passes.

1. It checks:
   - DMI: vendor `LENOVO`, product name `83AA*` or product version containing `14APU8`
   - `/sys/kernel/security/lockdown` is `[none]`
   - `CONFIG_ACPI_TABLE_UPGRADE=y` in the running kernel's config
   - no other override of the table is loaded already
2. It reads the live table from `/sys/firmware/acpi/tables/SSDT*`, matched by OEM id `LENOVO` and OEM table id `UPEP`, and decompiles it with `iasl -d`.
3. It requires exactly one `Notify (\_SB.PCI0.GPP8.NVME, 0x02)`, inside function 7 of the Modern Standby UUID:
   - no such line at all: "nothing to fix", exit 0
   - a line anywhere else: "looks different", exit 1
4. It deletes that one line, raises the `DefinitionBlock` OEM revision by 1 and compiles with `iasl -oa` (no optimisation, so the bytes stay close to the original).
5. It decompiles the result again and requires a diff of exactly 3 lines: the revision line in and out, and the removed Notify.
6. It writes the table as `kernel/firmware/acpi/tind-lenovo-14apu8-suspend.aml` into an uncompressed newc cpio at `/boot/tind-acpi-lenovo-14apu8-suspend.cpio`.
7. It writes `/etc/default/grub.d/tind-acpi-override.cfg` with `GRUB_EARLY_INITRD_LINUX_CUSTOM` listing every `/boot/tind-acpi-*.cpio`, so GRUB loads them before the initrd for every kernel. Then it runs `update-grub`. If `update-grub` fails, the cpio and the setting are taken back.
8. It records the BIOS version and date, the revision change and both sha256 sums in `/var/lib/tind/fixes/lenovo-14apu8-suspend`.

At the next boot the kernel log shows `ACPI: Table Upgrade: override [SSDT-LENOVO-    UPEP]`.

**Do not:**

- copy a prebuilt `.aml` from another machine or another BIOS version. Always build from the machine's own table, which is what `apply` does.
- edit any other line of the table.
- leave the override in place across a BIOS update.

**Test.** `os/scripts/test-tind-fix.sh` in the Tind repo checks all of this against a made-up table in a fake root.

**If it goes wrong at boot.** In the GRUB menu, press `e` on the Tind entry and remove `/tind-acpi-lenovo-14apu8-suspend.cpio` from the `initrd` line, then boot with Ctrl+X. Then run `sudo tind-fix remove lenovo-14apu8-suspend`.

# Tind fixes

Some computer models need a fix that Tind does not apply on its own, because it only suits that one model. Each such fix has its own folder here, with a README that explains the problem and the fix.

```
tind-fix list                   # all fixes, and which ones fit this computer
tind-fix status                 # the fixes that fit this computer, and whether they are applied
sudo tind-fix apply <fix>       # apply a fix (most need a restart afterwards)
sudo tind-fix remove <fix>      # undo it
```

`tind-report` also shows, on its `Fixes:` line, the fixes that fit the computer.

## For AI assistants and maintainers

**Layout of a fix:**

| What | Where |
| --- | --- |
| The script | `/usr/lib/tind/fixes/<fix>`, executable |
| The README | `/usr/share/tind/fixes/<fix>/README.md` |
| State, while applied | `/var/lib/tind/fixes/<fix>` |

**Subcommands every fix script must answer:**

| Subcommand | What it does |
| --- | --- |
| `match` | Exits 0 if this computer is the model the fix is for. |
| `describe` | Prints one line: model and problem. |
| `status [--short]` | Prints the state. `--short` prints one line, for `tind-report`. |
| `apply` | Checks everything first and changes nothing unless every check passes. Must be safe to run twice. |
| `remove` | Undoes `apply` completely. |

**Rules for a new fix:**

- Fixes that change ACPI tables put one uncompressed cpio per fix at `/boot/tind-acpi-<fix>.cpio`, and rewrite `/etc/default/grub.d/tind-acpi-override.cfg` so that `GRUB_EARLY_INITRD_LINUX_CUSTOM` lists all of them.
- Every fix needs a test in `os/scripts/` that runs in CI.
- A fix is never applied automatically.

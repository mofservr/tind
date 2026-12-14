#!/bin/bash
# Test tind-fix and the lenovo-14apu8-suspend fix (tind-desktop 0.1.27) in a fake root: a made-up UPEP table
# (os/scripts/fixtures/upep-test.dsl) compiled with iasl, faked DMI, lockdown, kernel config, kernel log and
# update-grub. Checks that apply removes exactly the one Notify line and raises the revision, writes the cpio,
# the GRUB setting and the state file, and that every refusal changes nothing.
set -u
cd "$(dirname "$0")/.." || exit 1
fixscript="$PWD/packages/tind-desktop/usr/lib/tind/fixes/lenovo-14apu8-suspend"
tindfix="$PWD/packages/tind-desktop/usr/bin/tind-fix"
fixture="$PWD/scripts/fixtures/upep-test.dsl"
ID=lenovo-14apu8-suspend
rc=0
for t in iasl cpio; do
    command -v "$t" >/dev/null || { echo "FAIL $t is not installed (apt-get install acpica-tools cpio)"; exit 1; }
done
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# fake_root DIR NOTIFY_MODE (real|none|wrong|case8) [product_name] [lockdown] [kconfig] [klog]
fake_root() {
    local R="$1" mode="$2" pn="${3:-83AA}" lock="${4:-[none] integrity confidentiality}"
    local kc="${5:-CONFIG_ACPI_TABLE_UPGRADE=y}" kl="${6:-}"
    rm -rf "$R"; mkdir -p "$R/sys/class/dmi/id" "$R/sys/firmware/acpi/tables" "$R/sys/kernel/security" \
        "$R/sys/power/suspend_stats" "$R/boot" "$R/etc/default/grub.d" "$R/src"
    echo LENOVO > "$R/sys/class/dmi/id/sys_vendor"
    echo "$pn" > "$R/sys/class/dmi/id/product_name"
    echo "Yoga Slim 7 14APU8" > "$R/sys/class/dmi/id/product_version"
    [ "$pn" = 83AA ] || echo "IdeaPad 5 14ABR8" > "$R/sys/class/dmi/id/product_version"
    echo M6CN44WW > "$R/sys/class/dmi/id/bios_version"
    echo 02/17/2025 > "$R/sys/class/dmi/id/bios_date"
    echo "$lock" > "$R/sys/kernel/security/lockdown"
    echo 0 > "$R/sys/power/suspend_stats/last_hw_sleep"
    echo 0 > "$R/sys/power/suspend_stats/success"
    echo "$kc" > "$R/kconfig"
    printf '[    0.000000] Linux version 7.3.4+deb13-amd64\n%s\n' "$kl" > "$R/klog"
    local here="" wrong="" c8="" n="Notify (\\_SB.PCI0.GPP8.NVME, 0x02)"
    case "$mode" in real) here="$n" ;; wrong) wrong="$n" ;; case8) c8="$n" ;; esac
    sed -e "s/NOTIFY_HERE/$(printf '%s' "$here" | sed 's/[\\&/]/\\&/g')/" \
        -e "s/WRONG_PLACE/$(printf '%s' "$wrong" | sed 's/[\\&/]/\\&/g')/" \
        -e "s/CASE8_PLACE/$(printf '%s' "$c8" | sed 's/[\\&/]/\\&/g')/" "$fixture" > "$R/src/upep.dsl"
    (cd "$R/src" && iasl -p upep upep.dsl >/dev/null 2>&1) || { echo "FAIL fixture does not compile ($mode)"; exit 1; }
    # a second, unrelated SSDT first, so the table has to be found by its OEM ids
    printf 'SSDT\0\0\0\0\2\0LENOVOOTHER   ' > "$R/sys/firmware/acpi/tables/SSDT1"
    cp "$R/src/upep.aml" "$R/sys/firmware/acpi/tables/SSDT2"
    printf '#!/bin/sh\necho update-grub >> "%s/grub.log"\nexit "${FAKE_GRUB_RC:-0}"\n' "$R" > "$R/update-grub"
    chmod +x "$R/update-grub"
}
fx() { # fx ROOT ARGS...: run the fix script against the fake root
    local R="$1"; shift
    TIND_FIX_ROOT="$R" TIND_FIX_UPDATE_GRUB="$R/update-grub" TIND_FIX_KCONFIG="$R/kconfig" TIND_FIX_KLOG="$R/klog" \
        bash "$fixscript" "$@" 2>&1
}
tf() { # tf ROOT ARGS...: run tind-fix with the fix folder of this repo
    local R="$1"; shift
    TIND_FIX_ROOT="$R" TIND_FIX_UPDATE_GRUB="$R/update-grub" TIND_FIX_KCONFIG="$R/kconfig" TIND_FIX_KLOG="$R/klog" \
        TIND_FIX_LIB="$(dirname "$fixscript")" bash "$tindfix" "$@" 2>&1
}
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; rc=1; }
untouched() { # untouched ROOT NAME: no cpio, no GRUB setting, no state, update-grub not run
    if [ ! -e "$1/boot/tind-acpi-$ID.cpio" ] && [ ! -e "$1/etc/default/grub.d/tind-acpi-override.cfg" ] &&
       [ ! -e "$1/var/lib/tind/fixes/$ID" ] && [ ! -e "$1/grub.log" ]; then ok "$2: nothing changed"
    else bad "$2: something was written"; fi
}

# 1. apply on the right machine with the faulty line
R="$work/a"; fake_root "$R" real
out="$(fx "$R" apply)"; r=$?
if [ "$r" = 0 ] && grep -q 'Restart the computer' <<< "$out"; then ok "apply: succeeds"; else bad "apply: rc $r: $out"; fi
mkdir -p "$work/x" && (cd "$work/x" && cpio -idm --quiet < "$R/boot/tind-acpi-$ID.cpio") 2>/dev/null
aml="$work/x/kernel/firmware/acpi/tind-$ID.aml"
if [ -s "$aml" ]; then ok "apply: cpio holds kernel/firmware/acpi/tind-$ID.aml"; else bad "apply: cpio content"; fi
if [ "$(dd if="$aml" bs=1 skip=16 count=4 2>/dev/null)" = "UPEP" ]; then ok "apply: table keeps its OEM table id"; else bad "apply: OEM table id"; fi
(cd "$work/x" && cp "$aml" fixed.aml && iasl -d fixed.aml >/dev/null 2>&1)
(cd "$R/src" && cp upep.aml orig.aml && iasl -d orig.aml >/dev/null 2>&1)
d="$(diff <(grep -v '^ \*\|^/\*\|^$' "$R/src/orig.dsl") <(grep -v '^ \*\|^/\*\|^$' "$work/x/fixed.dsl") | grep '^[<>]')"
if [ "$(grep -c . <<< "$d")" = 3 ] && grep -qE '^<[[:space:]]+Notify \(\\_SB\.PCI0\.GPP8\.NVME, 0x02\)' <<< "$d" && grep -q '> DefinitionBlock.*"UPEP", 0x00000002)' <<< "$d"; then
    ok "apply: only the Notify line removed and the revision raised to 2"
else bad "apply: unexpected table diff: $d"; fi
if grep -qx 'GRUB_EARLY_INITRD_LINUX_CUSTOM="tind-acpi-lenovo-14apu8-suspend.cpio"' "$R/etc/default/grub.d/tind-acpi-override.cfg"; then
    ok "apply: GRUB loads the cpio before the initrd"; else bad "apply: GRUB setting"; fi
if [ "$(grep -c . "$R/grub.log")" = 1 ]; then ok "apply: update-grub ran once"; else bad "apply: update-grub runs: $(cat "$R/grub.log" 2>&1)"; fi
if grep -qx 'bios_version=M6CN44WW' "$R/var/lib/tind/fixes/$ID" && grep -q '^table_revision=0x00000001->0x00000002$' "$R/var/lib/tind/fixes/$ID"; then
    ok "apply: state records the BIOS version and revision"; else bad "apply: state file: $(cat "$R/var/lib/tind/fixes/$ID" 2>&1)"; fi

# 2. a second apply, status and list
out="$(fx "$R" apply)"
if grep -q 'Already applied' <<< "$out" && [ "$(grep -c . "$R/grub.log")" = 1 ]; then ok "apply again: says so, changes nothing"; else bad "apply again: $out"; fi
out="$(tf "$R" status --short)"
if grep -q "^$ID: applied, loaded this boot: no, no sleep yet since this start" <<< "$out"; then ok "status --short: applied, not loaded before a restart"; else bad "status --short: $out"; fi
printf '[    0.000000] Linux version 7.3.4+deb13-amd64\n[    0.003728] ACPI: Table Upgrade: override [SSDT-LENOVO-    UPEP]\n' > "$R/klog"
out="$(tf "$R" status)"
if grep -q 'Loaded now:   yes' <<< "$out" && grep -q 'Last sleep:   no sleep yet since this start' <<< "$out"; then ok "status: loaded after the restart, no sleep yet (not a 0)"; else bad "status after restart: $out"; fi
echo 1 > "$R/sys/power/suspend_stats/success"; echo 148692047 > "$R/sys/power/suspend_stats/last_hw_sleep"
out="$(tf "$R" status)"
if grep -q 'Last sleep:   148692047' <<< "$out"; then ok "status: shows the last hardware sleep after a suspend"; else bad "status after suspend: $out"; fi
: > "$R/klog"
out="$(tf "$R" status --short)"
if grep -q "loaded this boot: unknown" <<< "$out"; then ok "status: kernel log unreadable (normal user) gives unknown, not no"; else bad "status unreadable log: $out"; fi
printf '[    0.000000] Linux version 7.3.4+deb13-amd64\n[    0.003728] ACPI: Table Upgrade: override [SSDT-LENOVO-    UPEP]\n' > "$R/klog"
out="$(tf "$R" list)"
if grep -q "^$ID" <<< "$out" && grep -q 'fits this computer' <<< "$out"; then ok "list: shows the fix and that it fits"; else bad "list: $out"; fi
echo M6CN45WW > "$R/sys/class/dmi/id/bios_version"
out="$(tf "$R" status)"
if grep -q 'BIOS changed since the fix was applied (M6CN44WW -> M6CN45WW)' <<< "$out"; then ok "status: warns after a BIOS update"; else bad "status after BIOS update: $out"; fi
echo M6CN44WW > "$R/sys/class/dmi/id/bios_version"

# 3. remove
out="$(fx "$R" remove)"; r=$?
if [ "$r" = 0 ] && [ ! -e "$R/boot/tind-acpi-$ID.cpio" ] && [ ! -e "$R/etc/default/grub.d/tind-acpi-override.cfg" ] &&
   [ ! -e "$R/var/lib/tind/fixes/$ID" ] && [ "$(grep -c . "$R/grub.log")" = 2 ]; then
    ok "remove: cpio, GRUB setting and state gone, update-grub ran"
else bad "remove: rc $r: $out"; fi
out="$(fx "$R" remove)"
if grep -q 'Not applied' <<< "$out"; then ok "remove again: nothing to remove"; else bad "remove again: $out"; fi

# 4. refusals: each changes nothing
R="$work/b"; fake_root "$R" real 82XY
out="$(fx "$R" apply)"; r=$?
if [ "$r" = 1 ] && grep -q 'only for the Lenovo Yoga Slim 7 14APU8' <<< "$out"; then ok "other model: refused"; else bad "other model: rc $r: $out"; fi
untouched "$R" "other model"
out="$(tf "$R" list)"
if grep -q 'not for this computer' <<< "$out"; then ok "list on another model: not for this computer"; else bad "list other model: $out"; fi
out="$(tf "$R" status --short)"
if [ "$out" = "none for this computer" ]; then ok "status --short on another model: none"; else bad "status --short other model: $out"; fi

R="$work/c"; fake_root "$R" real 83AA "none [integrity] confidentiality"
out="$(fx "$R" apply)"; r=$?
if [ "$r" = 1 ] && grep -q 'Secure Boot is on' <<< "$out"; then ok "Secure Boot on: refused with the reason"; else bad "Secure Boot: rc $r: $out"; fi
untouched "$R" "Secure Boot on"

R="$work/d"; fake_root "$R" real 83AA "[none] integrity" "# CONFIG_ACPI_TABLE_UPGRADE is not set"
out="$(fx "$R" apply)"; r=$?
if [ "$r" = 1 ] && grep -q 'CONFIG_ACPI_TABLE_UPGRADE' <<< "$out"; then ok "kernel without table upgrade: refused"; else bad "kconfig: rc $r: $out"; fi
untouched "$R" "kernel without table upgrade"

R="$work/e"; fake_root "$R" none
out="$(fx "$R" apply)"; r=$?
if [ "$r" = 0 ] && grep -q 'does not have the faulty line' <<< "$out"; then ok "BIOS without the line: nothing to fix"; else bad "no line: rc $r: $out"; fi
untouched "$R" "BIOS without the line"

R="$work/f"; fake_root "$R" wrong
out="$(fx "$R" apply)"; r=$?
if [ "$r" = 1 ] && grep -q 'looks different' <<< "$out"; then ok "Notify outside function 7: refused as an unknown table"; else bad "wrong place: rc $r: $out"; fi
untouched "$R" "Notify outside function 7"

R="$work/f8"; fake_root "$R" case8
out="$(fx "$R" apply)"; r=$?
if [ "$r" = 1 ] && grep -q 'looks different' <<< "$out"; then ok "Notify in function 8 of the same UUID: refused"; else bad "case 8: rc $r: $out"; fi
untouched "$R" "Notify in function 8"

R="$work/g"; fake_root "$R" real 83AA "[none] integrity" "CONFIG_ACPI_TABLE_UPGRADE=y" "ACPI: Table Upgrade: override [SSDT-LENOVO-    UPEP]"
out="$(fx "$R" apply)"; r=$?
if [ "$r" = 1 ] && grep -q 'already loaded' <<< "$out"; then ok "hand-made override loaded: refused"; else bad "hand-made override: rc $r: $out"; fi
untouched "$R" "hand-made override loaded"

R="$work/h"; fake_root "$R" real
out="$(FAKE_GRUB_RC=1 fx "$R" apply)"; r=$?
if [ "$r" = 1 ] && [ ! -e "$R/boot/tind-acpi-$ID.cpio" ] && [ ! -e "$R/etc/default/grub.d/tind-acpi-override.cfg" ] &&
   [ ! -e "$R/var/lib/tind/fixes/$ID" ]; then ok "update-grub fails: cpio and GRUB setting taken back"; else bad "update-grub failure: rc $r: $out"; fi

out="$(tf "$work/a" apply no-such-fix)"; r=$?
if [ "$r" = 2 ] && grep -q 'Unknown fix' <<< "$out"; then ok "tind-fix: unknown fix name refused"; else bad "unknown fix: rc $r: $out"; fi

[ "$rc" = 0 ] && echo "tind-fix: all ok" || echo "tind-fix: FAILED"
exit "$rc"

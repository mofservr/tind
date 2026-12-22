#!/bin/bash
# The installer package (tind-installer):
#  1. the version the installer shows is the one in os-release;
#  2. bootloader-config with faked mount, findmnt, lsblk and chroot: the encryption packages come from the image
#     without internet, a missing one stops the installation, and grub-pc is told the disk, not a partition.
set -u
cd "$(dirname "$0")/.." || exit 1
rc=0
ok() { echo "ok   $*"; }
fail() { echo "FAIL $*"; rc=1; }

want="$(sed -n 's/^VERSION_ID="\(.*\)"/\1/p' packages/tind-branding/usr/share/tind/os-release 2>/dev/null)"
[ -n "$want" ] || want="$(grep -rhoP '^VERSION_ID="\K[^"]+' packages/tind-branding | head -1)"
desc=packages/tind-installer/usr/share/calamares/branding/tind/branding.desc
for k in version shortVersion; do
    got="$(sed -n "s/^    $k: *//p" "$desc")"
    if [ -n "$want" ] && [ "$got" = "$want" ]; then ok "$k is $want, as in os-release"; else fail "$k is '$got', os-release says '$want'"; fi
done
for k in versionedName shortVersionedName; do
    got="$(sed -n "s/^    $k: *//p" "$desc")"
    if [ "$got" = "Tind $want" ]; then ok "$k is Tind $want"; else fail "$k is '$got', not 'Tind $want'"; fi
done

script="$PWD/packages/tind-installer/usr/lib/tind/bootloader-config"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
cat > "$work/bin/mount" <<'F'
#!/bin/bash
echo "proc on $T/calamares-root/proc type proc (rw)"
F
cat > "$work/bin/findmnt" <<'F'
#!/bin/bash
cat "$T/rootdev"
F
# a virtio disk vda with vda2, and on encrypted installs luks-x on top of vda2; only the calls the script makes
cat > "$work/bin/lsblk" <<'F'
#!/bin/bash
case "$*" in
    "-nrso NAME,TYPE /dev/mapper/luks-x") printf 'luks-x crypt\nvda2 part\nvda disk\n' ;;
    "-nrso NAME,TYPE /dev/vda2") printf 'vda2 part\nvda disk\n' ;;
esac
F
cat > "$work/bin/chroot" <<'F'
#!/bin/bash
root="$1"; shift
echo "$*" >> "$T/calls"
case "$*" in
    *"apt-get install -y /usr/share/tind/offline/luks/"*) [ ! -e "$T/bad-debs" ] || exit 1; touch "$T/have-luks" ;;
    *"apt-get install -y cryptsetup-initramfs"*) [ -e "$T/online" ] || exit 100; touch "$T/have-luks" ;;
    "dpkg -s cryptsetup-initramfs") [ -e "$T/have-luks" ] && echo "Status: install ok installed" || exit 1 ;;
    "dpkg -s grub-efi-amd64") exit 0 ;;
    debconf-set-selections) cat >> "$T/debconf" ;;
    *"-s install"*) echo "Remv grub-efi-amd64 [2.12]" ;;
    "test "*) test -d "$root/usr/lib/grub/i386-pc" ;;
esac
F
chmod +x "$work/bin/"*
run() {   # NAME ROOTDEV BOOT(uefi|bios) FLAGS...
    export T="$work/$1"; local dev="$2" boot="$3" f; shift 3
    mkdir -p "$T/calamares-root/etc/initramfs-tools/conf.d" "$T/calamares-root/usr/share/tind/offline/luks" "$T/calamares-root/usr/lib/grub/i386-pc"
    echo "$dev" > "$T/rootdev"; : > "$T/calls"; : > "$T/debconf"
    touch "$T/calamares-root/usr/share/tind/offline/grub-pc_2.12_amd64.deb" "$T/calamares-root/usr/share/tind/offline/luks/cryptsetup-initramfs_2.7_all.deb"
    for f in "$@"; do case "$f" in no-debs) rm "$T/calamares-root/usr/share/tind/offline/luks/"*.deb ;; *) touch "$T/$f" ;; esac; done
    # the firmware check looks at /sys: point it at a folder that is there or not
    sed "s#/sys/firmware/efi/efivars#$T/efivars#" "$script" > "$T/script"; [ "$boot" = bios ] || mkdir "$T/efivars"
    PATH="$work/bin:$PATH" bash "$T/script" > "$T/out" 2>&1
}
run plain /dev/vda2 uefi; r=$?
if [ $r = 0 ] && ! grep -q cryptsetup "$T/calls" && [ ! -e "$T/calamares-root/usr/share/tind/offline" ]; then ok "not encrypted: no encryption packages, the offline files are gone"; else fail "not encrypted: exit $r, $(cat "$T/out")"; fi
run luks /dev/mapper/luks-x uefi; r=$?
if [ $r = 0 ] && grep -q 'offline/luks' "$T/calls" && ! grep -q 'install -y cryptsetup-initramfs' "$T/calls" && [ -s "$T/calamares-root/etc/initramfs-tools/conf.d/initramfs-permissions" ]; then ok "encrypted: installed from the image, no internet asked"; else fail "encrypted: exit $r, $(cat "$T/out")"; fi
run luksnet /dev/mapper/luks-x uefi no-debs online; r=$?
if [ $r = 0 ] && grep -q 'install -y cryptsetup-initramfs' "$T/calls"; then ok "encrypted, nothing on the image: from the internet"; else fail "encrypted online: exit $r, $(cat "$T/out")"; fi
run luksbad /dev/mapper/luks-x uefi bad-debs; r=$?
if [ $r != 0 ] && grep -q 'not be able to unlock' "$T/out" && ! grep -q update-grub "$T/calls"; then ok "encrypted, packages missing: the installation stops"; else fail "encrypted without packages went on: exit $r, $(cat "$T/out")"; fi
run bios /dev/vda2 bios
if grep -q 'install_devices multiselect /dev/vda$' "$T/debconf"; then ok "BIOS: grub-pc goes to the disk"; else fail "BIOS: $(cat "$T/debconf" "$T/out")"; fi
run biosluks /dev/mapper/luks-x bios
if grep -q 'install_devices multiselect /dev/vda$' "$T/debconf"; then ok "BIOS, encrypted: grub-pc goes to the disk, not the partition"; else fail "BIOS encrypted: $(cat "$T/debconf" "$T/out")"; fi
exit "$rc"

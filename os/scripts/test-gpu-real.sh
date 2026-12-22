#!/bin/bash
# gpu-driver with Debian's real packages, in a throw-away Debian 13 container (CI, job gpu; never on a real computer:
# it installs and removes packages). lspci reads a made-up computer, so the real nvidia-detect decides about the cards.
#   test-gpu-real.sh DEB_OF_TIND_GRAPHICS
set -u
deb="$(readlink -f "$1")"
rc=0; ok() { echo "ok   $*"; }; fail() { echo "FAIL $*"; rc=1; }
export DEBIAN_FRONTEND=noninteractive
[ -e /.dockerenv ] || [ -n "${TIND_THROWAWAY:-}" ] || { echo "only in a throw-away container"; exit 2; }

for f in /etc/apt/sources.list.d/*.sources; do sed -i 's/^Components: .*/Components: main contrib non-free non-free-firmware/' "$f"; done
dpkg --add-architecture i386; apt-get update -qq
apt-get install -y -qq --no-install-recommends pciutils pci.ids kmod >/dev/null 2>&1
# no systemd in here
dpkg-divert --local --rename --add /usr/bin/systemctl >/dev/null; printf '#!/bin/sh\nexit 0\n' > /usr/bin/systemctl; chmod +x /usr/bin/systemctl
printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d; chmod +x /usr/sbin/policy-rc.d

mkdir -p /opt/fake
cat > /opt/fake/lspci <<'F'
#!/bin/sh
[ "$1" = --version ] && exec /usr/bin/lspci --version   # nvidia-detect asks this first; not together with -F
exec /usr/bin/lspci -F /opt/fake/computer "$@"
F
chmod +x /opt/fake/lspci
dev() {   # SLOT VENDOR DEVICE CLASS SUBCLASS (hex): one device in lspci -x form
    printf '%s device\n00: %s %s %s %s 07 00 10 00 a1 00 %s %s 00 00 00 00\n' "$1" "${2:2:2}" "${2:0:2}" "${3:2:2}" "${3:0:2}" "$5" "$4"
    printf '10: 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00\n20: 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00\n30: 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00\n\n'
}
hw() {
    case "$1" in
        amd) dev 05:00.0 1002 15bf 03 00 ;;
        940mx) dev 00:02.0 8086 1916 03 00; dev 01:00.0 10de 134d 03 02 ;;
        gtx760) dev 01:00.0 10de 1187 03 00 ;;
        rtx3060) dev 01:00.0 10de 2503 03 00 ;;
    esac > /opt/fake/computer
}
run() { PATH="/opt/fake:$PATH" /usr/lib/tind/gpu-driver "$@"; }
nv() { dpkg-query -W -f='${db:Status-Abbrev} ${binary:Package}\n' | awk '$1 == "ii" {print $2}' | grep -E 'nvidia|cuda|glx-alternative|^dkms|linux-headers|linux-kbuild' | grep -vE '^(nvidia-detect|firmware-nvidia-graphics|nvidia-installer-cleanup|nvidia-legacy-check)(:|$)'; }
list() { dpkg-query -W -f='${db:Status-Abbrev} ${binary:Package}\n' | awk '$1 == "ii" {print $2}' | sort; }
size() { dpkg-query -W -f='${Installed-Size}\n' | awk '{s += $1} END {print int(s / 1024)}'; }

echo "== install tind-graphics as on the ISO"
apt-get install -y "$deb" xserver-xorg nvidia-driver-libs:i386 mesa-vulkan-drivers:i386 > /tmp/i.log 2>&1 || { tail -30 /tmp/i.log; fail "tind-graphics does not install"; exit 1; }
if [ "$(nv | grep -cE '^nvidia-(driver|kernel-dkms)$')" = 2 ]; then ok "the driver comes with it"; else fail "the driver did not come with it"; fi
full="$(size)"; list > /tmp/full

echo "== what the real nvidia-detect says"
for c in "amd none" "940mx supported" "rtx3060 supported" "gtx760 unsupported"; do
    read -r m w <<<"$c"; hw "$m"; s="$(run status)"; echo "$m: $s"
    if grep -q "^card $w," <<<"$s"; then ok "$m is $w"; else fail "$m should be $w"; PATH="/opt/fake:$PATH" nvidia-detect; fi
done

echo "== no NVIDIA card"
hw amd; run auto > /tmp/r.log 2>&1 || { tail -30 /tmp/r.log; fail "removing ended with an error"; }
list > /tmp/after; echo "removed: $(comm -23 /tmp/full /tmp/after | tr '\n' ' ')"
echo "size: $full MB, then $(size) MB"
if [ -z "$(nv)" ]; then ok "nothing of the driver is left"; else fail "left: $(nv | tr '\n' ' ')"; grep '^gpu-driver' /tmp/r.log | cut -c1-600; fi
for p in tind-graphics nvidia-detect mesa-vulkan-drivers mesa-vulkan-drivers:i386 libgl1-mesa-dri mesa-va-drivers sudo xserver-xorg keyboard-configuration gcc vulkan-tools mokutil firmware-amd-graphics; do
    dpkg-query -W -f='${db:Status-Abbrev}\n' "$p" 2>/dev/null | grep -q '^ii' || fail "$p went with it"
done
if apt-get check -qq; then ok "apt is consistent"; else fail "apt is broken"; fi
if [ -e /etc/modprobe.d/nvidia-blacklists-nouveau.conf ] || grep -rqs '^blacklist nouveau' /etc/modprobe.d /usr/lib/modprobe.d; then fail "nouveau is still blacklisted"; else ok "nouveau is not blacklisted"; fi
if ldconfig -p | grep -q 'libGL.so.1 '; then ok "libGL is there"; else fail "libGL is gone"; fi
run auto | tee /tmp/r2.log; if grep -q 'nothing to do' /tmp/r2.log; then ok "the next boot does nothing"; else fail "the next boot did something"; fi

echo "== a GeForce 940MX shows up"
hw 940mx; run auto > /tmp/r3.log 2>&1 || { tail -30 /tmp/r3.log; fail "installing ended with an error"; }
if [ "$(nv | grep -cE '^nvidia-(driver|kernel-dkms)$')" = 2 ] && [ "$(cat /var/lib/tind/gpu-driver)" = installed ]; then ok "the driver is installed"; else fail "the driver is not installed: $(cat /var/lib/tind/gpu-driver)"; tail -40 /tmp/r3.log; fi
dkms status; if dkms status | grep -q 'nvidia-current.*installed'; then ok "its kernel module is built"; else fail "its kernel module is not built"; fi
if apt-get check -qq; then ok "apt is consistent"; else fail "apt is broken"; fi

echo "== a card too old for it (GTX 760)"
hw gtx760; run auto > /tmp/r4.log 2>&1; if [ -z "$(nv)" ]; then ok "the driver goes again"; else fail "left: $(nv | tr '\n' ' ')"; tail -5 /tmp/r4.log; fi
[ $rc = 0 ] && echo "GPU REAL TEST PASSED" || echo "GPU REAL TEST FAILED"
exit $rc

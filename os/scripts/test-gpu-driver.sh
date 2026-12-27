#!/bin/bash
# gpu-driver: NVIDIA's driver follows the hardware. Real apt and dpkg on a made-up archive in a scratch root (empty
# packages with the names and relations that matter; tind-graphics has its real ones), with a faked lspci and
# nvidia-detect. The real Debian packages are tested by the gpu job in build.yml. Needs root (dpkg --root).
set -u
cd "$(dirname "$0")/.." || exit 1
pkgs="$PWD/packages"; script="$pkgs/tind-graphics/usr/lib/tind/gpu-driver"
rc=0; ok() { echo "ok   $*"; }; fail() { echo "FAIL $*"; rc=1; }
w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT; chmod 755 "$w"
repo="$w/repo"; mkdir -p "$repo" "$w/bin"

deb() {   # NAME VERSION ARCH "Field: value"...
    local d="$w/b" n="$1" v="$2" a="$3"; shift 3; rm -rf "$d"; mkdir -p "$d/DEBIAN"
    { printf 'Package: %s\nVersion: %s\nArchitecture: %s\nMaintainer: T <t@example.invalid>\nDescription: test\n' "$n" "$v" "$a"; for f in "$@"; do [ -z "$f" ] || echo "$f"; done; } > "$d/DEBIAN/control"
    if [ -n "${POSTINST:-}" ]; then printf '%s\n' "$POSTINST" > "$d/DEBIAN/postinst"; chmod 755 "$d/DEBIAN/postinst"; fi
    dpkg-deb --root-owner-group -Znone --build "$d" "$repo/${n}_${v}_$a.deb" >/dev/null
}
index() { (cd "$repo" && apt-ftparchive packages . > Packages 2>/dev/null); apt-get update -qq; }
ctl="$pkgs/tind-graphics/DEBIAN/control"
dep="$(grep '^Depends:' "$ctl")"; rec="$(grep '^Recommends:' "$ctl")"; ver="$(sed -n 's/^Version: //p' "$ctl")"
# everything tind-graphics names, without relations; the ones that matter are built after this
for p in $(sed 's/^[A-Za-z]*://; s/,/ /g' <<<"$dep $(sed 's/^Recommends://' <<<"$rec")"); do deb "$p" 1 amd64; done
V=550
for a in amd64 i386; do
    for l in libglx-nvidia0 libnvidia-glcore; do deb "$l" $V $a "Multi-Arch: same"; done
    deb nvidia-driver-libs $V $a "Multi-Arch: same" "Depends: libglx-nvidia0, libnvidia-glcore$([ $a = amd64 ] || echo ", mesa-libgallium")"
    deb nvidia-vulkan-icd $V $a "Multi-Arch: same" "Depends: libglx-nvidia0"
    deb mesa-vulkan-drivers 1 $a "Multi-Arch: same"; deb mesa-libgallium 1 $a "Multi-Arch: same"
done
deb nvidia-driver $V amd64 "Depends: nvidia-driver-libs, nvidia-alternative, nvidia-kernel-dkms, xserver-xorg-video-nvidia" "Recommends: nvidia-settings, nvidia-persistenced"
deb nvidia-kernel-dkms $V amd64 "Depends: dkms, nvidia-kernel-support" "Recommends: firmware-nvidia-gsp"
# the X server wants a video driver: on Tind that was NVIDIA's alone, so apt wanted to bring all others (CI, 22 Dec 2026)
deb xserver-xorg 1 amd64 "Depends: xserver-xorg-video-all | xorg-driver-video"; deb xserver-xorg-video-all 1 amd64
deb xserver-xorg-video-nvidia $V amd64 "Provides: xorg-driver-video"; deb xserver-xorg-video-fbdev 1 amd64 "Provides: xorg-driver-video"
deb nvidia-settings $V amd64 "Depends: libxnvctrl0"; deb nvidia-detect $V amd64
for p in nvidia-alternative nvidia-persistenced nvidia-kernel-support libxnvctrl0 firmware-nvidia-gsp firmware-nvidia-graphics; do deb $p $V amd64; done
deb dkms 3 all "Depends: gcc, make, patch" "Recommends: linux-headers-686-pae | linux-headers-amd64, sudo"
deb linux-headers-amd64 6.12 amd64 "Depends: linux-headers-6.12, linux-kbuild-6.12"
deb linux-headers-6.12 1 amd64 "Depends: linux-kbuild-6.12"
for p in linux-kbuild-6.12 gcc make patch sudo old-orphan leftover steam-installer linux-image-amd64 gnome-shell; do deb $p 1 amd64; done
deb firmware-misc-nonfree 1 all "Recommends: firmware-nvidia-graphics"; deb xone-dkms 1 all "Depends: dkms"
deb leftover 1 amd64 "Depends: old-orphan"; deb my-cuda-app 1 amd64 "Depends: nvidia-driver-libs"
deb tind-graphics 0.1.9 all "Depends: curl, gnupg, dkms, mokutil, linux-headers-amd64, nvidia-driver, nvidia-kernel-dkms, nvidia-vulkan-icd, nvidia-detect, mesa-vulkan-drivers" "Recommends: nvidia-settings"

cat > "$w/bin/lspci" <<'F'
#!/bin/sh
cat "$W/lspci"
F
cat > "$w/bin/nvidia-detect" <<'F'
#!/bin/sh
cat "$W/detect"
F
printf '#!/bin/sh\ncat "$W/lsmod" 2>/dev/null; exit 0\n' > "$w/bin/lsmod"
printf '#!/bin/sh\necho "${KERNEL:-6.12}"\n' > "$w/bin/uname"
for c in dpkg-query dpkg-divert; do printf '#!/bin/sh\nexec /usr/bin/%s --admindir="$ROOT/var/lib/dpkg" "$@"\n' $c > "$w/bin/$c"; done
# plain dpkg: architectures of the scratch root; apt calls the real one with --root (DPkg::Options below)
cat > "$w/bin/dpkg" <<'F'
#!/bin/sh
case "$1" in --print-foreign-architectures) exec /usr/bin/dpkg --root="$ROOT" "$@" ;; *) exec /usr/bin/dpkg "$@" ;; esac
F
chmod +x "$w/bin/"*
export W="$w"
root() {   # NAME: a fresh scratch root, used by everything after it
    export ROOT="$w/root-$1" TIND_STATE_DIR="$w/state-$1" TIND_CMDLINE="$w/cmdline" APT_CONFIG="$w/apt-$1.conf"
    mkdir -p "$ROOT"/{etc/apt/apt.conf.d,etc/apt/preferences.d,etc/apt/sources.list.d,var/lib/dpkg/{info,updates},var/lib/apt/lists/partial,var/cache/apt/archives/partial,var/log/apt}
    : > "$ROOT/var/lib/dpkg/status"; echo i386 > "$ROOT/var/lib/dpkg/arch-extra"; printf 'amd64\ni386\n' > "$ROOT/var/lib/dpkg/arch"
    echo "deb [trusted=yes] file:$repo ./" > "$ROOT/etc/apt/sources.list"; echo "quiet" > "$w/cmdline"; : > "$w/lsmod"
    cat > "$APT_CONFIG" <<C
Dir "$ROOT/"; Dir::State::status "$ROOT/var/lib/dpkg/status"; Dir::Bin::dpkg "/usr/bin/dpkg"; Dir::Log "$ROOT/var/log/apt";
APT::Architecture "amd64"; APT::Architectures { "amd64"; "i386"; }; APT::Install-Recommends "true"; APT::Sandbox::User "root";
DPkg::Options { "--root=$ROOT"; "--force-unsafe-io"; }; Acquire::Languages "none"; DPkg::Post-Invoke ""; DPkg::Pre-Install-Pkgs ""; APT::Update::Post-Invoke-Success "";
#clear DPkg::Post-Invoke; 
#clear DPkg::Pre-Install-Pkgs;
#clear APT::Update::Post-Invoke-Success;
#clear APT::Update::Post-Invoke;
C
    apt-get update -qq || fail "apt-get update in $1"
}
apti() { DEBIAN_FRONTEND=noninteractive apt-get -y -qq install "$@" > "$w/apt.log" 2>&1 || { fail "apt install $*"; tail -5 "$w/apt.log"; }; }
has() { "$w/bin/dpkg-query" -W -f='${db:Status-Abbrev}\n' "$1" 2>/dev/null | grep -q '^ii'; }
all() { local p; for p in "$@"; do has "$p" || { echo "missing: $p"; return 1; }; done; }
none() { local p; for p in "$@"; do ! has "$p" || { echo "still there: $p"; return 1; }; done; }
run() { PATH="$w/bin:$PATH" bash "$script" "$@" > "$w/out" 2>&1; }
want() { local n="$1"; shift; if m="$("$@")"; then ok "$n"; else fail "$n: $m; $(tail -4 "$w/out" | tr '\n' '|')"; fi; }
said() { if grep -qF -- "$2" "$w/out"; then ok "$1"; else fail "$1: $(tail -3 "$w/out" | tr '\n' '|')"; fi; }
hw() {   # amd | new (a supported card) | old | blank
    local amd='05:00.0 VGA compatible controller [0300]: Advanced Micro Devices, Inc. [AMD/ATI] Phoenix [1002:15bf]' int='00:02.0 VGA compatible controller [0300]: Intel Corporation HD Graphics 520 [8086:1916]'
    case "$1" in
        amd) echo "$amd" > "$w/lspci"; echo 'No NVIDIA GPU detected.' > "$w/detect" ;;
        new) printf '%s\n01:00.0 3D controller [0302]: NVIDIA Corporation GM108M [GeForce 940MX] [10de:134d] (rev a2)\n' "$int" > "$w/lspci"
             printf 'Checking card:  NVIDIA Corporation GM108M [GeForce 940MX]\nYour card is supported by all driver versions.\nIt is recommended to install the\n    nvidia-driver\npackage.\n' > "$w/detect" ;;
        old) echo '01:00.0 VGA compatible controller [0300]: NVIDIA Corporation GK104 [GeForce GTX 760] [10de:1187]' > "$w/lspci"
             echo 'Uh oh. Your card is not supported by any driver version up to 550.' > "$w/detect" ;;
        blank) : > "$w/lspci"; : > "$w/detect" ;;
    esac
}
NV="nvidia-driver nvidia-kernel-dkms nvidia-driver-libs nvidia-vulkan-icd nvidia-settings nvidia-alternative nvidia-kernel-support nvidia-persistenced libglx-nvidia0 libnvidia-glcore xserver-xorg-video-nvidia firmware-nvidia-gsp"
BUILD="dkms linux-headers-amd64 linux-headers-6.12 linux-kbuild-6.12"
KEEP="xserver-xorg sudo gcc make patch libxnvctrl0 tind-graphics nvidia-detect mesa-vulkan-drivers firmware-misc-nonfree firmware-nvidia-graphics gnome-shell linux-image-amd64"
(cd "$repo" && apt-ftparchive packages . > Packages 2>/dev/null)

echo "-- upgrade from 0.1.9 on a computer without a card, then the first boot"
root amd; hw amd
apti tind-graphics=0.1.9 firmware-misc-nonfree gnome-shell linux-image-amd64 leftover xserver-xorg
apt-mark auto leftover >/dev/null; deb tind-graphics "$ver" all "$dep" "$rec"; index
# shellcheck disable=SC2086
want "0.1.9 has the driver and the build tools" all $NV $BUILD
apt-get -s --autoremove dist-upgrade > "$w/out"; grep -qE '^Remv (nvidia-driver|nvidia-kernel-dkms|dkms|linux-headers-amd64) ' "$w/out" && fail "the upgrade itself would remove the driver, also with a card" || ok "the upgrade itself removes nothing of the driver"
apti tind-graphics
run auto || fail "auto failed: $(tail -3 "$w/out")"
# shellcheck disable=SC2086
want "no card: the driver is gone" none $NV
# shellcheck disable=SC2086
want "no card: the module build tools are gone" none $BUILD
# shellcheck disable=SC2086
want "no card: the rest stays, with nouveau's firmware and nvidia-detect" all $KEEP
want "no card: packages that were unused before are left alone" all leftover old-orphan
apt-get check -qq && ok "apt is consistent"
run auto; said "the next boot does nothing" "nothing to do"
deb tind-graphics 9.9 all "$dep" "$rec"; index; DEBIAN_FRONTEND=noninteractive apt-get -y -qq dist-upgrade > "$w/apt.log" 2>&1
[ "$("$w/bin/dpkg-query" -W -f='${Version}' tind-graphics)" = 9.9 ] || fail "tind-graphics was not upgraded"
# shellcheck disable=SC2086
want "a later tind-graphics update does not bring the driver back" none $NV $BUILD
rm "$repo/tind-graphics_9.9_all.deb"

echo "-- a card is added to that computer"
hw new; run auto || fail "auto failed: $(tail -3 "$w/out")"
want "card added: the driver and headers are installed" all nvidia-driver nvidia-kernel-dkms nvidia-vulkan-icd linux-headers-amd64
[ "$(cat "$TIND_STATE_DIR/gpu-driver")" = installed ] && ok "card added: the login notice asks for a restart" || fail "state is $(cat "$TIND_STATE_DIR/gpu-driver")"
hw amd; run auto; said "card gone for now: the driver stays" "there has been one"
want "card gone for now: still installed" all nvidia-driver
run forget; want "tind-gpu remove-driver: gone, with the tools" none nvidia-driver nvidia-kernel-dkms $BUILD

echo "-- installer, live session, unreadable hardware"
index; root inst; hw new; apti tind-graphics gnome-shell xserver-xorg
# shellcheck disable=SC2086
want "the ISO's install has the driver" all $NV $BUILD
run installer; want "installer with a card: the driver stays" all nvidia-driver dkms
hw blank; run installer; want "installer, hardware not readable: the driver stays" all nvidia-driver
echo "boot=live quiet" > "$w/cmdline"; hw amd; run auto; said "live session: untouched" "live session"
run installer; want "installer without a card: gone, offline" none nvidia-driver dkms linux-headers-amd64 libglx-nvidia0

echo "-- a card too old for the driver"
root old; hw old; apti tind-graphics; run auto; want "too old: the driver goes, nouveau is used" none nvidia-driver nvidia-kernel-dkms
root own; hw old; apti tind-graphics; echo 'nvidia 1 0' > "$w/lsmod"; run auto; want "too old for Debian's, but a driver is running: untouched" all nvidia-driver

echo "-- what the user installed"
root steam; hw amd; apti tind-graphics steam-installer nvidia-driver-libs:i386 mesa-vulkan-drivers:i386; run auto
want "Steam's 32-bit NVIDIA libraries go too" none nvidia-driver nvidia-driver-libs nvidia-driver-libs:i386 libglx-nvidia0:i386
want "Steam and Mesa's stay" all steam-installer mesa-vulkan-drivers:i386
hw new; run auto; want "Steam and a card: 32-bit libraries installed with the driver" all nvidia-driver nvidia-driver-libs:i386
root cuda; hw amd; apti tind-graphics my-cuda-app; run auto; said "something installed by hand needs it: left in place" "my-cuda-app"
want "something installed by hand needs it: untouched" all nvidia-driver my-cuda-app
root xone; hw amd; apti tind-graphics xone-dkms; run auto; want "another kernel module: the driver goes" none nvidia-driver
want "another kernel module: the build tools stay" all xone-dkms dkms gcc linux-headers-amd64
root dev; hw amd; apti tind-graphics gcc make; apt-mark manual gcc make > /dev/null; run auto; want "a compiler installed by hand stays" all gcc make
root hdr; hw amd; apti tind-graphics; apt-mark manual linux-headers-6.12 >/dev/null; run auto; want "headers installed by hand: they stay with their tools, the driver goes" all linux-headers-6.12 linux-kbuild-6.12
want "headers installed by hand: the driver is gone" none nvidia-driver nvidia-kernel-dkms
HEADERS="linux-headers-amd64 linux-headers-6.12 linux-kbuild-6.12"     # as setup-security does for Proton VPN
root proton; hw amd; apti tind-graphics; apt-mark manual linux-headers-amd64 >/dev/null; run auto
want "headers for Proton VPN: they stay" all $HEADERS
want "headers for Proton VPN: the driver and dkms go" none nvidia-driver nvidia-kernel-dkms dkms
hw new; run auto; want "headers for Proton VPN, a card is added: the driver is installed" all nvidia-driver nvidia-kernel-dkms dkms
hw amd; run forget; want "headers for Proton VPN: they stay after tind-gpu remove-driver" all $HEADERS
want "headers for Proton VPN: remove-driver takes the driver and dkms" none nvidia-driver nvidia-kernel-dkms dkms

echo "-- the driver does not build"
root bad; hw amd; apti tind-graphics; run auto; hw new
mv "$repo/nvidia-kernel-dkms_${V}_amd64.deb" "$w/good.deb"; POSTINST=$'#!/bin/sh\n[ "$1" != configure ]' deb nvidia-kernel-dkms $V amd64 "Depends: dkms, nvidia-kernel-support" "Recommends: firmware-nvidia-gsp"; index
KERNEL=7.3 run auto && ok "a failed build ends cleanly" || fail "auto returned an error"
want "a failed build is taken out again" none nvidia-driver nvidia-kernel-dkms
apt-get check -qq 2>/dev/null && [ -z "$("$w/bin/dpkg-query" -W -f='${db:Status-Abbrev} ${Package}\n' | grep -vE '^(ii|rc|un)')" ] && ok "a failed build does not break apt" || fail "apt is broken after a failed build"
KERNEL=7.3 run auto; said "not tried again on the same kernel" "not trying again"
mv "$w/good.deb" "$repo/nvidia-kernel-dkms_${V}_amd64.deb"; index
KERNEL=6.12 run auto; want "tried again on another kernel" all nvidia-driver nvidia-kernel-dkms
root off; hw amd; apti tind-graphics; run auto; hw new; mv "$repo" "$w/away"; if run auto; then fail "offline was reported as done"; else ok "offline: ends with an error, so systemd tries again"; fi
[ "$(cat "$TIND_STATE_DIR/gpu-driver")" = offline ] && want "offline: nothing half installed" none nvidia-driver
mv "$w/away" "$repo"; run auto; want "online again: installed" all nvidia-driver
exit $rc

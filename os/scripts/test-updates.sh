#!/bin/bash
# Silent updates beyond Debian's and Tind's own packages (24 Dec 2026):
#  1. flatpak-update with faked flatpak, busctl and systemd-ac-power: once a day, not on battery, not on a metered
#     connection, nothing to do without apps, a failure is tried again and never fails the service;
#  2. every vendor repository a box adds is in the unattended-upgrades list, and nothing else is.
set -u
cd "$(dirname "$0")/.." || exit 1
job="$PWD/packages/tind-desktop/usr/lib/tind/flatpak-update"
conf="$PWD/packages/tind-archive-keyring/etc/apt/apt.conf.d/52tind-unattended-upgrades"
rc=0
ok() { echo "ok   $*"; }
fail() { echo "FAIL $*"; rc=1; }
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cat > "$work/bin/flatpak" <<'F'
#!/bin/bash
echo "$*" >> "$W/calls"
case "$1" in list) cat "$W/apps" ;; update) exit "$(cat "$W/fail")" ;; esac
F
printf '#!/bin/sh\ncat "$W/metered"\n' > "$work/bin/busctl"
printf '#!/bin/sh\nexit "$(cat "$W/ac")"\n' > "$work/bin/systemd-ac-power"
chmod +x "$work/bin/"*
export W="$work"
reset() { rm -f "$work/st/flatpak-updated"; echo app/x > "$work/apps"; echo 0 > "$work/fail"; echo "u 4" > "$work/metered"; echo 0 > "$work/ac"; : > "$work/calls"; }
run() { TIND_STAMP_DIR="$work/st" HOME="$work/home" XDG_STATE_HOME='' PATH="$work/bin:$PATH" bash "$job" "$@"; echo "exit $?"; }
check() { # check DESCRIPTION OUTPUT PATTERN updated|not
    local did=not
    if grep -q '^update' "$work/calls"; then did=updated; fi
    if grep -q -- "$3" <<< "$2" && grep -q '^exit 0$' <<< "$2" && [ "$did" = "$4" ]; then ok "$1"; else fail "$1: $did, '$2'"; fi
}
echo "-- flatpak-update"
reset; check "updates" "$(run)" 'up to date' updated
grep -qx 'update --system -y --noninteractive' "$work/calls" && ok "for everyone, no questions" || fail "call: $(cat "$work/calls")"
: > "$work/calls"; check "not twice a day" "$(run)" 'less than 20 hours' not
touch -d '21 hours ago' "$work/st/flatpak-updated"; check "again the next day" "$(run)" 'up to date' updated
reset; echo 1 > "$work/ac"; check "not on battery" "$(run)" 'on battery' not
reset; echo "u 1" > "$work/metered"; check "not on a metered connection" "$(run)" 'metered' not
reset; echo "u 3" > "$work/metered"; check "not on a phone's hotspot" "$(run)" 'metered' not
reset; : > "$work/metered"; check "without NetworkManager's answer it updates" "$(run)" 'up to date' updated
reset; : > "$work/apps"; check "no Flatpak apps" "$(run)" 'no Flatpak apps' not
reset; echo 1 > "$work/fail"; check "a failed try is not an error" "$(run)" 'did not finish' updated
[ ! -e "$work/st/flatpak-updated" ] && ok "and is tried again" || fail "a failed try counts as done"
reset; check "a user's own apps" "$(run --user)" 'up to date' updated
grep -qx 'update --user -y --noninteractive' "$work/calls" && ok "only theirs" || fail "call: $(cat "$work/calls")"

echo "-- vendor repositories"
listed="$(sed -n 's/.*"site=\([^"]*\)".*/\1/p' "$conf" | sort)"
used="$(grep -rhoE 'https://(updates\.signal\.org|packages\.microsoft\.com|downloads\.claude\.ai|repo\.protonvpn\.com)' packages/tind-extras/usr/lib/tind | sed 's|https://||' | sort -u)"
if [ -n "$listed" ] && [ "$listed" = "$used" ]; then ok "listed: $(echo "$listed" | tr '\n' ' ')"; else fail "listed: $listed, used by the boxes: $used"; fi
# a box that adds another repository must add it to the list too (or say here why not)
other="$(grep -rhoE '^URIs: https?://[^/]+' packages/tind-extras/usr/lib/tind | sed 's|.*//||' | sort -u | grep -vxF "$listed")"
if [ -z "$other" ]; then ok "no repository is left out"; else fail "not updated silently: $other"; fi
if grep -q '"origin=Tind"' "$conf"; then ok "Tind's own packages still are"; else fail "origin=Tind is gone"; fi
for t in system user; do
    f="packages/tind-desktop/usr/lib/systemd/$t/tind-flatpak-update"
    if [ -r "$f.timer" ] && grep -q '^ExecStart=/usr/lib/tind/flatpak-update' "$f.service"; then ok "$t timer"; else fail "$t timer"; fi
done
exit "$rc"

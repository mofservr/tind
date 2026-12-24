#!/bin/bash
# Tind Apps (tind-optins, tind-extras), per-app choice of 10 Nov 2026:
#  1. every box's APPS ids match the ids its setup script takes (pick_apps), and every package or Flatpak an APPS
#     check names is installed by that script, so the window's "installed" cannot drift from what the scripts do;
#  2. `tind-optins --status` with faked dpkg-query, flatpak and apt-cache: alternatives, all-of checks, apt? hiding,
#     box states installed, partial and missing;
#  3. pick_apps and want in extras-lib.sh; the window's Python compiles;
#  4. the progress bar (24 Dec 2026): optin-install --progress and its lines with faked apt-get and flatpak, and what
#     tind_apps_progress.py makes of them (app # of #, a bar that only goes forward, the time left).
set -u
cd "$(dirname "$0")/.." || exit 1
optins="$PWD/packages/tind-optins/usr/share/tind/optins.d"
cli="$PWD/packages/tind-optins/usr/bin/tind-optins"
lib="$PWD/packages/tind-extras/usr/lib/tind/extras-lib.sh"
rc=0
fail() { echo "FAIL $*"; rc=1; }
ok() { echo "ok   $*"; }

echo "-- APPS lines against the box scripts"
for f in "$optins"/*.optin; do
    box="$(basename "$f" .optin)"
    # shellcheck disable=SC1090
    eval "$(unset NAME DESC STATUS SCRIPT APT_PACKAGES APPS; . "$f"
            printf 'script=%q apt=%q apps=%q\n' "${SCRIPT:-}" "${APT_PACKAGES:-}" "${APPS:-}")"
    # shellcheck disable=SC2154  # set by the eval above
    ids="$(printf '%s\n' "$apps" | awk -F'|' 'NF>=4 {print $1}' | sort | tr '\n' ' ')"
    [ -n "$ids" ] || { fail "$box: no APPS lines"; continue; }
    # shellcheck disable=SC2154
    if [ -n "$script" ]; then
        src="$PWD/packages/tind-extras${script}"
        [ -r "$src" ] || { fail "$box: $script not in tind-extras"; continue; }
        want_ids="$(sed -n 's/^pick_apps "\([^"]*\)".*/\1/p' "$src" | tr ' ' '\n' | sort | tr '\n' ' ')"
        if [ "$ids" = "$want_ids" ]; then ok "$box: ids match $script"; else fail "$box: APPS ids '$ids' vs pick_apps '$want_ids'"; fi
        text="$(cat "$src")"
    else
        # shellcheck disable=SC2154
        text="$apt"
    fi
    while IFS='|' read -r id _name _about check size; do
        [ -n "$id" ] || continue
        if [[ ! "$size" =~ ^[0-9]+$ ]]; then fail "$box:$id: no size at the end of its APPS line"; fi
        for alt in $check; do
            for p in $(tr '+' ' ' <<< "${alt#*:}"); do
                if grep -qwF -- "$p" <<< "$text"; then :; else fail "$box:$id: $p is not installed by ${script:-APT_PACKAGES}"; fi
            done
        done
    done <<< "$apps"
done

echo "-- tind-optins --status with faked package tools"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cat > "$work/bin/dpkg-query" <<'F'
#!/bin/bash
for p in "${@:3}"; do if grep -qx "$p" "$ST/apt" 2>/dev/null; then echo "$p ii "; else echo "no packages found matching $p" >&2; fi; done
exit 1
F
cat > "$work/bin/flatpak" <<'F'
#!/bin/bash
cat "$ST/flatpak" 2>/dev/null; true
F
cat > "$work/bin/apt-cache" <<'F'
#!/bin/bash
grep -qx "$2" "$ST/known" 2>/dev/null
F
chmod +x "$work/bin/"*
export ST="$work" TIND_OPTINS_DIR="$optins"
st() { PATH="$work/bin:$PATH" bash "$cli" --status; }
line() { st | awk -F'\t' -v k="$1" -v a="$2" -v b="$3" '$1==k && $2==a && $3==b'; }
expect() { # expect DESCRIPTION ACTUAL PATTERN
    if grep -qE -- "$3" <<< "$2"; then ok "$1"; else fail "$1: got '$2'"; fi
}
: > "$work/apt"; : > "$work/flatpak"; : > "$work/known"
expect "nothing installed: Games missing" "$(st | awk -F'\t' '$1=="box" && $2=="gaming"')" $'\tmissing\t0/6\t'
expect "Xbox drivers hidden when Debian lacks them" "$(line app gaming xbox)" '^$'
echo xone-dkms > "$work/known"
expect "Xbox drivers offered when Debian has one" "$(line app gaming xbox)" $'\tmissing\t'
printf '%s\n' nextcloud-desktop git build-essential pipx > "$work/apt"
expect "Nextcloud alone: productivity partial" "$(st | awk -F'\t' '$1=="box" && $2=="productivity"')" $'\tpartial\t1/2\t'
expect "Nextcloud installed" "$(line app productivity nextcloud)" $'\tinstalled\t'
expect "all-of check: basics missing without gh" "$(line app developer basics)" $'\tmissing\t'
echo gh >> "$work/apt"
expect "all-of check: basics installed with gh" "$(line app developer basics)" $'\tinstalled\t'
echo org.strawberrymusicplayer.strawberry > "$work/flatpak"
expect "alternative: Strawberry from Flathub counts" "$(line app entertainment strawberry)" $'\tinstalled\t'
expect "status ends with the size" "$(line app gaming steam)" $'\t[0-9]+$'
gone=" telegram inkscape kdenlive obs blender wireshark nmap mtr remmina virt-manager mangohud "
for a in $(st | awk -F'\t' '$1=="app" {print $3}'); do if [[ "$gone" == *" $a "* ]]; then fail "$a is back in Tind Apps (taken out 24 Dec 2026)"; fi; done
printf '%s\n' libreoffice-writer libreoffice-calc libreoffice-impress >> "$work/apt"
expect "whole box installed" "$(st | awk -F'\t' '$1=="box" && $2=="productivity"')" $'\tinstalled\t2/2\t'
expect "--list runs" "$(PATH="$work/bin:$PATH" bash "$cli" --list)" 'productivity:nextcloud +\[installed\]'
expect "install refuses a bad spec" "$(bash "$cli" install 'gaming:steam;rm' 2>&1)" 'invalid'
expect "install refuses an unknown box" "$(bash "$cli" install nosuchbox 2>&1)" 'unknown box'

echo "-- pick_apps and want"
pw() { ( need_root() { :; }; # shellcheck source=/dev/null
         . "$lib"; pick_apps "a b c" "$@" >/dev/null; for x in a b c; do if want "$x"; then printf '%s' "$x"; fi; done ) 2>/dev/null; }
expect "no names: whole box" "$(pw)" '^abc$'
expect "one name" "$(pw b)" '^b$'
expect "commas" "$(pw a,c)" '^ac$'
# shellcheck source=/dev/null
( . "$lib"; pick_apps "a b c" d >/dev/null 2>&1 ); r=$?
if [ "$r" = 2 ]; then ok "unknown name stops with 2"; else fail "unknown name: exit $r"; fi

echo "-- install one app after the other, with progress"
h="$work/helper"; mkdir -p "$h/bin" "$h/lib" "$h/log"
# the helper and the library with their fixed paths pointed at this test; two made-up boxes
sed -e "s|^DIR=.*|DIR=$h|" -e "s|^LOG=.*|LOG=$h/log/optins.log|" -e "s|/usr/lib/tind/extras-lib.sh|$lib|" \
    packages/tind-optins/usr/lib/tind/optin-install > "$h/optin-install"
for b in one two; do
    printf 'NAME="%s"\nSCRIPT="%s"\nAPPS="\na|App A||apt:a|10\nb|App B||apt:b|100\nbad|Bad||apt:bad|10\n"\n' "$b" "$h/setup" > "$h/$b.optin"
done
cat > "$h/setup" <<F
#!/bin/bash
set -euo pipefail
. "$lib"
pick_apps "a b bad" "\$@"
apt-get update
if want a; then apt_install a; fi
if want b; then flatpak_install org.example.B; fi
if want bad; then apt_install bad; fi
F
cat > "$h/bin/apt-get" <<'F'
#!/bin/bash
fd=""; for a in "$@"; do case "$a" in APT::Status-Fd=*) fd="${a#*=}" ;; esac; done
last="${!#}"
if [ "$last" = a ] && [ ! -e "$H/waited" ]; then touch "$H/waited"; echo "E: Could not get lock /var/lib/dpkg/lock"; exit 100; fi
if [ -n "$fd" ]; then
    printf 'dlstatus:1:50.0:Retrieving file 1 of 1\npmstatus:%s:i386:80.5:Unpacking\n' "$last" >&"$fd"
fi
[ "$last" != bad ] || { echo "E: Unable to locate package bad"; exit 100; }
echo "installed $last"
F
cat > "$h/bin/flatpak" <<'F'
#!/bin/bash
[ "$1" = install ] || exit 0
echo "Looking for matches..."; echo "Installing 1/2..."; echo "Installing 1/2...  ###   50%  3.2 MB/s  00:12"
echo "Installing 2/2...  ######  100%"; echo "Installation complete."
F
printf '#!/bin/sh\nexit 0\n' > "$h/bin/sleep"
chmod +x "$h/bin/"* "$h/setup"
out="$(H="$h" PATH="$h/bin:$PATH" bash "$h/optin-install" --progress one:a,bad two:b)"; r=$?
want_lines="@total 3
@app 1 one a
@step
@step
@wait
@step
dlstatus:1:50.0:Retrieving file 1 of 1
pmstatus:a:i386:80.5:Unpacking
@done one a
@app 2 one bad
@step
@step
dlstatus:1:50.0:Retrieving file 1 of 1
pmstatus:bad:i386:80.5:Unpacking
@failed one bad
@app 3 two b
@step
@step
@flatpak 25
@flatpak 100
@done two b"
if [ "$out" = "$want_lines" ]; then ok "progress lines"; else fail "progress lines: $(diff <(echo "$want_lines") <(echo "$out") | head -20)"; fi
if [ "$r" = 1 ]; then ok "a failed app gives exit 1, and the next app is still installed"; else fail "exit $r with a failed app"; fi
expect "the output is in the log" "$(cat "$h/log/optins.log")" 'Unable to locate package bad'
expect "the terminal gets words, not progress lines" "$(H="$h" PATH="$h/bin:$PATH" bash "$h/optin-install" one:a 2>&1)" 'Installing app 1 of 1: App A'
if H="$h" PATH="$h/bin:$PATH" bash "$h/optin-install" one:a 2>&1 | grep -q '^@\|status:'; then fail "progress lines in the terminal"; else ok "no progress lines in the terminal"; fi
expect "a whole box is its apps one by one" "$(H="$h" PATH="$h/bin:$PATH" bash "$h/optin-install" --progress two)" '^@total 3'
if python3 -B - "$PWD/packages/tind-optins/usr/lib/tind" "$out" <<'P'
import sys
sys.path.insert(0, sys.argv[1])
from tind_apps_progress import Progress, words
now = [0.0]
p = Progress([('one', 'a', 'App A', 10), ('one', 'bad', 'Bad', 10), ('two', 'b', 'App B', 100)], clock=lambda: now[0])
assert p.headline() == 'Waiting for your password…' and p.fraction() == 0
now[0] = 300                                     # a slow password does not count
seen, heads, details = [0], [], []
for line in sys.argv[2].splitlines():
    p.feed(line)
    now[0] += 5
    seen.append(p.fraction()); heads.append(p.headline()); details.append(p.detail())
assert seen == sorted(seen), seen                # never backwards
assert abs(seen[-1] - 1) < 1e-9, seen[-1]
assert 'Installing app 1 of 3: App A' in heads and 'Installing app 3 of 3: App B' in heads, heads
assert 'Waiting for another update to finish…' in details, details
assert any(d.startswith('Downloading · ') for d in details) and any('left' in d for d in details), details
assert p.failed == [('one', 'bad')]
# half done after 100 seconds means about 100 seconds left
q = Progress([('x', 'a', 'A', 85), ('x', 'b', 'B', 85)], clock=lambda: now[0])
q.feed('@app 1 x a'); now[0] += 100; q.feed('@done x a'); q.feed('@app 2 x b')
assert abs(q.seconds_left() - 100) < 1e-6 and q.detail() == 'Preparing · about 2 minutes left', q.detail()
now[0] += 60
assert q.detail().startswith('Still working'), q.detail()
assert [words(s) for s in (10, 60, 200, 4000)] == ['less than a minute left', 'about 1 minute left', 'about 3 minutes left', 'about 1 h 7 min left']
P
then ok "app # of #, the bar and the time left"; else fail "tind_apps_progress.py"; fi

echo "-- the window compiles"
if python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$PWD/packages/tind-optins/usr/lib/tind/tind-apps-window"; then
    ok "tind-apps-window parses"
else
    fail "tind-apps-window does not parse"
fi
exit "$rc"

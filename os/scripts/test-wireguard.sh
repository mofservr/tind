#!/bin/bash
# shellcheck disable=SC2034  # variables are read inside the eval'd check conditions
# Test tind-enroll and the tunnel's watchdog with faked nmcli, resolvectl, wg, ip and logger:
#  - the endpoint name is looked up only through the DNS of the links that carry the default route,
#    never through the tunnel's own link;
#  - refresh writes the new address into the profile and reconnects only when it changed;
#  - a profile from 0.3.1 or older (name in the profile) is taken over;
#  - no answer on this network keeps the address the profile has;
#  - apply refuses blocks that cannot work, and says so when the server does not answer;
#  - names under servr.no go back to the network's own DNS while the tunnel's DNS is silent.
# All addresses are from the ranges reserved for documentation.
# It tests Tind's logic, not real NetworkManager or systemd-resolved.
set -u
cd "$(dirname "$0")/.." || exit 1
enroll="$PWD/packages/tind-wireguard/usr/bin/tind-enroll"
watchdog="$PWD/packages/tind-wireguard/usr/lib/tind/wireguard-watchdog"
rc=0
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# setup DIR ENDPOINT_IN_PROFILE: a fake world where wlan0 and the tunnel both carry routes
setup() {
    local d="$1"
    mkdir -p "$d/bin" "$d/keys"
    cat > "$d/profile" <<P
[connection]
id=tind-servr
type=wireguard
interface-name=tind-servr

[wireguard-peer.SERVERKEYSERVERKEYSERVERKEYSERVERKEYSERVERK=]
endpoint=$2
allowed-ips=192.0.2.0/24;
persistent-keepalive=25

[ipv4]
dns=${TD_DNS:-192.0.2.53};
${TD_PRIO-dns-priority=-1600}
method=manual
P
    echo "${2}" > "$d/wg-endpoint"
    cat > "$d/bin/nmcli" <<F
#!/bin/sh
echo "\$*" >> "$d/nmcli.calls"
case "\$*" in
    "-t -f NAME,FILENAME connection show") echo "Wired:/x/Wired.nmconnection"; echo "tind-servr:$d/profile" ;;
    "-t -f NAME connection show") echo Wired; echo tind-servr ;;
    "-t -g GENERAL.STATE connection show tind-servr") [ -n "\${TD_STATE:-}" ] && exit 0; echo activated ;;
    "connection modify tind-servr ipv4.dns-priority "*) [ -n "\${TD_NOMODIFY:-}" ] || sed -i "s/^method=manual/dns-priority=\$5\nmethod=manual/" "$d/profile" ;;
esac
exit 0
F
    cat > "$d/bin/ip" <<F
#!/bin/sh
case "\$*" in
    "neigh show"*) echo "198.51.100.1 lladdr \${TD_GWMAC:-aa:aa:aa:00:00:01} REACHABLE"; exit 0 ;;
esac
[ -n "\${TD_NOROUTE:-}" ] && exit 0
echo "default via 198.51.100.1 dev wlan0 proto dhcp metric 600"
echo "default dev tind-servr scope link metric 50"
F
    # the running tunnel: its endpoint lives in a file; the handshake age comes from TD_HSAGE
    cat > "$d/bin/wg" <<F
#!/bin/sh
k=SERVERKEYSERVERKEYSERVERKEYSERVERKEYSERVERK=
case "\$*" in
    "show tind-servr peers") echo "\$k" ;;
    "show tind-servr endpoints") printf '%s\\t%s\\n' "\$k" "\$(cat "$d/wg-endpoint")" ;;
    pubkey) cat ;;
    "show tind-servr latest-handshakes") [ -n "\${TD_NOHS:-}" ] && { echo "\$k 0"; exit 0; }; echo "\$k \$(( \$(date +%s) - \${TD_HSAGE:-10} ))" ;;
    "set tind-servr peer \$k endpoint "*) echo "\$6" > "$d/wg-endpoint"; echo "\$*" >> "$d/wg.calls" ;;
    *) exit 1 ;;
esac
F
    # each network's DNS gives its own answer; the tunnel's DNS servers and domains live in files
    echo "192.0.2.53" > "$d/link-dns"; echo "~servr.no" > "$d/link-domain"
    cat > "$d/bin/resolvectl" <<F
#!/bin/sh
case "\$1 \$2" in
    "dns tind-servr") echo "\$3" > "$d/link-dns"; exit 0 ;;
    "domain tind-servr") [ \$# -gt 2 ] && echo "\$3" > "$d/link-domain" || echo "Link 9 (tind-servr): \$(cat "$d/link-domain")"; exit 0 ;;
esac
[ "\$*" = domain ] && { echo "Global:"; echo "Link 3 (wlan0):"; echo "Link 9 (tind-servr): \$(cat "$d/link-domain")"; [ -n "\${TD_PROTON:-}" ] && echo "Link 13 (proton0): ~."; exit 0; }
dev=""; name=""; while [ \$# -gt 0 ]; do [ "\$1" = "-i" ] && dev="\$2"; name="\$1"; shift; done
case "\$dev" in
    tind-servr) echo "\$name: 203.0.113.7 -- link: tind-servr" ;;
    wlan0) [ -n "\${TD_NODNS:-}" ] && exit 1; echo "\$name: \${TD_ANSWER:-198.51.100.37} -- link: wlan0" ;;
    proton0) echo "\$name: 198.51.100.77 -- link: proton0" ;;
    *) exit 1 ;;
esac
F
    printf '#!/bin/sh\necho "$*" >> "%s/log"\n' "$d" > "$d/bin/logger"
    chmod +x "$d/bin/"*
}

run() { # run DIR ARGS...: tind-enroll with the fakes first in PATH
    local d="$1"; shift
    PATH="$d/bin:$PATH" TIND_WG_KEYDIR="$d/keys" "$enroll" "$@"
}

check() { # check NAME 'SHELL CONDITION' (evaluated whole, so && and ! stay inside the check)
    if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; rc=1; fi
}
ups() { grep -c "^connection up" "$1/nmcli.calls" 2>/dev/null || true; }
ep() { sed -n 's/^endpoint=//p' "$1/profile"; }

# 1. old profile with the name: taken over, address from wlan0's DNS (not the tunnel's answer)
d="$work/1"; setup "$d" vpn.example.org:51820
out="$(run "$d" refresh)"
check "old profile: name saved" 'grep -qx '\''vpn.example.org:51820'\'' "$d/keys/endpoint"'
check "old profile: address from the uplink, not the tunnel" 'grep -qx '\''endpoint=198.51.100.37:51820'\'' "$d/profile"'
check "old profile: reported changed and reconnected" '[ "$out" = changed ] && [ "$(ups "$d")" = 1 ]'
check "old profile: profile reloaded" 'grep -q "^connection load $d/profile" "$d/nmcli.calls"'

# 2. same answer again: nothing touched
out="$(run "$d" refresh)"
check "unchanged: no reconnect" '[ -z "$out" ] && [ "$(ups "$d")" = 1 ]'

# 3. another network answers with the public address: profile follows
out="$(TD_ANSWER=198.51.100.9 run "$d" refresh)"
check "moved: new address written" 'grep -qx '\''endpoint=198.51.100.9:51820'\'' "$d/profile"'
check "moved: reconnected once more" '[ "$out" = changed ] && [ "$(ups "$d")" = 2 ]'

# 4. no DNS answer on this network: keep the address, no reconnect
out="$(TD_NODNS=1 run "$d" refresh)"
check "no answer: address kept" 'grep -qx '\''endpoint=198.51.100.9:51820'\'' "$d/profile"'
check "no answer: no reconnect, logged" '[ -z "$out" ] && [ "$(ups "$d")" = 2 ] && grep -q "could not look up" "$d/log"'

# 5. offline (no default route): keep the address
out="$(TD_NOROUTE=1 run "$d" refresh)"
check "offline: address kept" '[ -z "$out" ] && grep -qx '\''endpoint=198.51.100.9:51820'\'' "$d/profile"'

# 5b. a tunnel from 0.3.4 or older gets its DNS priority, once
d="$work/5b"; TD_PRIO="" setup "$d" 198.51.100.37:51820; echo vpn.example.org:51820 > "$d/keys/endpoint"
out="$(run "$d" refresh)"
check "priority: set on an older tunnel, reconnected once" 'grep -qx "dns-priority=-1600" "$d/profile" && [ "$out" = changed ] && [ "$(ups "$d")" = 1 ]'
out="$(run "$d" refresh)"; check "priority: nothing the next time" '[ -z "$out" ] && [ "$(ups "$d")" = 1 ]'
d="$work/5c"; TD_PRIO="" setup "$d" 198.51.100.37:51820; echo vpn.example.org:51820 > "$d/keys/endpoint"
out="$(TD_STATE=off run "$d" refresh)"
check "priority: a tunnel that is off stays off" 'grep -qx "dns-priority=-1600" "$d/profile" && [ "$(ups "$d")" = 0 ]'
d="$work/5d"; TD_PRIO="" setup "$d" 198.51.100.37:51820; echo vpn.example.org:51820 > "$d/keys/endpoint"
out="$(TD_NOMODIFY=1 run "$d" refresh; TD_NOMODIFY=1 run "$d" refresh)"
check "priority: cannot be set, no reconnect every minute" '[ -z "$out" ] && [ "$(ups "$d")" = 0 ]'
d="$work/5e"; TD_PRIO="dns-priority=50" setup "$d" 198.51.100.37:51820; echo vpn.example.org:51820 > "$d/keys/endpoint"
run "$d" refresh >/dev/null; check "priority: the user's own stays" 'grep -qx "dns-priority=50" "$d/profile" && [ "$(ups "$d")" = 0 ]'

# 6. no tunnel installed: refresh does nothing and succeeds
d="$work/6"; setup "$d" x:1
printf '#!/bin/sh\necho "$*" >> "%s/nmcli.calls"\nexit 0\n' "$d" > "$d/bin/nmcli"
out="$(run "$d" refresh)"; r=$?
check "no tunnel: exit 0, nothing written" '[ "$r" = 0 ] && [ -z "$out" ] && [ ! -e "$d/keys/endpoint" ]'

# 7. the watchdog resets its handshake clock after a refresh that reconnected, and does not bounce
d="$work/7"; setup "$d" vpn.example.org:51820
printf '#!/bin/sh\necho changed\n' > "$d/bin/fake-enroll"; chmod +x "$d/bin/fake-enroll"
# a stale clock (no handshake for 1000 s) would make it bounce; after a reconnect it must not
mkdir -p "$d/state"; echo $(( $(date +%s) - 1000 )) > "$d/state/ref"
PATH="$d/bin:$PATH" TD_HSAGE=1000 TIND_ENROLL="$d/bin/fake-enroll" TIND_WG_STATE="$d/state" "$watchdog"
check "watchdog: clock reset after a reconnect, no bounce" '[ "$(cat "$d/state/ref")" -ge $(( $(date +%s) - 5 )) ] && ! grep -q "^connection down" "$d/nmcli.calls"'
# control: with nothing changed, the same stale clock does bounce
d="$work/8"; setup "$d" vpn.example.org:51820
printf '#!/bin/sh\nexit 0\n' > "$d/bin/fake-enroll"; chmod +x "$d/bin/fake-enroll"
mkdir -p "$d/state"; echo $(( $(date +%s) - 1000 )) > "$d/state/ref"
PATH="$d/bin:$PATH" TD_HSAGE=1000 TIND_ENROLL="$d/bin/fake-enroll" TIND_WG_STATE="$d/state" "$watchdog"
check "watchdog: stale tunnel still bounces" 'grep -q "^connection down" "$d/nmcli.calls"'

# 15. something moved the running tunnel away from the profile: put back, no reconnect
d="$work/15"; setup "$d" 198.51.100.9:51820
mkdir -p "$d/keys"; echo vpn.example.org:51820 > "$d/keys/endpoint"; echo 203.0.113.7:51820 > "$d/wg-endpoint"
out="$(TD_ANSWER=198.51.100.9 run "$d" refresh)"
check "drift: running tunnel put back on the profile" '[ -z "$out" ] && [ "$(cat "$d/wg-endpoint")" = 198.51.100.9:51820 ] && [ "$(ups "$d")" = 0 ]'

# 16. enrolment blocks. The fake "wg pubkey" returns the private key, so the device's own key is known here
own=OWNKEYOWNKEYOWNKEYOWNKEYOWNKEYOWNKEYOWNKEYO=
good="ADDRESS=192.0.2.12/32
SERVER_ENDPOINT=vpn.example.org:51820
SERVER_PUBLIC_KEY=SERVERKEYSERVERKEYSERVERKEYSERVERKEYSERVERK=
ALLOWED_IPS=192.0.2.53/32,203.0.113.0/24
DNS_SERVER=192.0.2.53"
d="$work/16"; setup "$d" x:1; echo "$own" > "$d/keys/private.key"
apply() { # apply BLOCK: sets out and r; the calls of this run only are in nmcli.calls
    printf '%s\n' "$1" > "$d/block"; : > "$d/nmcli.calls"
    out="$(PATH="$d/bin:$PATH" TIND_WG_KEYDIR="$d/keys" TIND_WG_RUN="$d/run" TIND_WG_WAIT=1 "$enroll" apply "$d/block" 2>&1)"; r=$?
}
deleted() { grep -q "^connection delete" "$d/nmcli.calls"; }
apply "$good"
check "block: good one installed, server answered" '[ "$r" = 0 ] && deleted && grep -q "the tunnel works" <<< "$out" && ! grep -q "NOT answered" <<< "$out"'
TD_NOHS=1 apply "$good"
check "block: no handshake is said, tunnel stays installed" '[ "$r" = 0 ] && grep -q "NOT answered" <<< "$out" && ! grep -q "tunnel works" <<< "$out" && grep -q "^connection up" "$d/nmcli.calls"'
apply "${good/SERVERKEYSERVERKEYSERVERKEYSERVERKEYSERVERK=/$own}"
check "block: the device's own key refused, old tunnel kept" '[ "$r" != 0 ] && grep -q "own key" <<< "$out" && ! deleted'
apply "$good
LAN_ENDPOINT=198.51.100.37:51820"
check "block: LAN_ENDPOINT is an unknown key, old tunnel kept" '[ "$r" != 0 ] && grep -q "unknown key .LAN_ENDPOINT" <<< "$out" && ! deleted'
apply "${good/DNS_SERVER=192.0.2.53/DNS_SERVER=192.0.2.54}"
check "block: DNS server outside ALLOWED_IPS refused, old tunnel kept" '[ "$r" != 0 ] && grep -q "not inside ALLOWED_IPS" <<< "$out" && ! deleted'
printf '#!/bin/sh\nexit 2\n' > "$d/bin/getent"; chmod +x "$d/bin/getent"
TD_NODNS=1 apply "$good"
check "block: endpoint cannot be looked up, old tunnel kept" '[ "$r" != 0 ] && grep -q "nothing was changed" <<< "$out" && ! deleted'

# 16b. pasting in a terminal: how many Ctrl-D it takes, with and without a line break at the end
ctrl_d() { # ctrl_d BLOCK_FILE: prints the number of Ctrl-D until tind-enroll is done
    PATH="$d/bin:$PATH" TIND_WG_KEYDIR="$d/keys" TIND_WG_RUN="$d/run" python3 - "$enroll" "$1" <<'P'
import os, pty, select, sys, time
pid, fd = pty.fork()
if pid == 0:
    os.execv(sys.argv[1], [sys.argv[1], "apply"])
def drain(seconds):  # False once the program is gone
    end = time.time() + seconds
    while time.time() < end:
        if select.select([fd], [], [], 0.1)[0]:
            try:
                if not os.read(fd, 4096): return False
            except OSError: return False
    return True
drain(1); os.write(fd, open(sys.argv[2], "rb").read()); drain(0.5)
n = 0
while n < 6:
    n += 1; os.write(fd, b"\x04")
    if not drain(1.5): break
print(n)
P
}
printf '%s\n' "$good" > "$d/with"; printf '%s' "$good" > "$d/without"; printf '%s\n# end' "$good" > "$d/comment"
check "paste: one Ctrl-D after Enter" '[ "$(ctrl_d "$d/with")" = 1 ]'
check "paste: two without Enter (the terminal's own rule), not three" '[ "$(ctrl_d "$d/without")" = 2 ] && [ "$(ctrl_d "$d/comment")" = 2 ]'

# 17. switched off: the watchdog leaves a tunnel that is down alone (no up, no refresh reconnect)
d="$work/17"; setup "$d" 198.51.100.9:51820
sed -i 's/echo activated/echo deactivated/' "$d/bin/nmcli"
printf '#!/bin/sh\nexit 0\n' > "$d/bin/fake-enroll"; chmod +x "$d/bin/fake-enroll"
mkdir -p "$d/state"; echo $(( $(date +%s) - 1000 )) > "$d/state/ref"
PATH="$d/bin:$PATH" TD_HSAGE=1000 TIND_ENROLL="$d/bin/fake-enroll" TIND_WG_STATE="$d/state" "$watchdog"
check "watchdog: a tunnel switched off stays off" '! grep -qE "^connection (up|down)" "$d/nmcli.calls"'

# 18. a lookup that keeps failing is logged once, not every minute
d="$work/18"; setup "$d" 198.51.100.9:51820
mkdir -p "$d/keys"; echo vpn.example.org:51820 > "$d/keys/endpoint"
for _ in 1 2 3; do TD_NODNS=1 PATH="$d/bin:$PATH" TIND_WG_KEYDIR="$d/keys" TIND_WG_RUN="$d/run" "$enroll" refresh >/dev/null; done
check "log: a repeated failure is logged once" '[ "$(grep -c "could not look up" "$d/log")" = 1 ]'

# 19. names go back to the network's DNS while the tunnel's DNS is silent, and return when it answers.
# A real little DNS server on this computer stands in for the tunnel's; its mode is in a file.
dns_py="$work/dns.py"
cat > "$dns_py" <<'P'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 0))
open(sys.argv[2], "w").write(str(s.getsockname()[1]))
while True:
    q, who = s.recvfrom(512)
    mode = open(sys.argv[1]).read().strip()
    if q[12:-4] != b"\x03apt\x05servr\x02no\x00" or q[-4:] != b"\x00\x01\x00\x01": mode = "servfail"
    if mode == "ok": s.sendto(q[:2] + b"\x81\x80\x00\x01\x00\x01\x00\x00\x00\x00" + q[12:] + b"\xc0\x0c\x00\x01\x00\x01\x00\x00\x00\x3c\x00\x04\xcb\x00\x71\x07", who)
    if mode == "servfail": s.sendto(q[:2] + b"\x81\x82\x00\x01\x00\x00\x00\x00\x00\x00" + q[12:], who)
    if mode == "empty": s.sendto(q[:2] + b"\x81\x80\x00\x01\x00\x00\x00\x00\x00\x00" + q[12:], who)
P
echo ok > "$work/mode"; python3 "$dns_py" "$work/mode" "$work/port" & dns_pid=$!
trap 'kill "$dns_pid" 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 50); do [ -s "$work/port" ] && break; sleep 0.1; done
d="$work/19"; TD_DNS=127.0.0.1 setup "$d" 198.51.100.9:51820
names() { PATH="$d/bin:$PATH" TIND_WG_KEYDIR="$d/keys" TIND_WG_RUN="$d/run" TIND_WG_DNS_PORT="$(cat "$work/port")" TIND_WG_DNS_WAIT=1 "$enroll" names; }
claimed() { grep -qx "~servr.no" "$d/link-domain"; }
names; names; names; names
check "names: DNS answers, nothing touched" 'claimed && [ ! -e "$d/run/names-failed" ]'
for mode in silent servfail empty; do
    echo "$mode" > "$work/mode"; names; names
    check "names, $mode: two failures change nothing" 'claimed'
    names
    check "names, $mode: given back on the third" '! claimed && [ -z "$(cat "$d/link-dns")" ] && [ -e "$d/run/names-released" ]'
    echo "~servr.no" > "$d/link-domain"; names
    check "names, $mode: given back again after a reconnect" '! claimed'
    echo ok > "$work/mode"; names
    check "names, $mode: back to the tunnel when it answers" 'claimed && grep -qx 127.0.0.1 "$d/link-dns" && [ ! -e "$d/run/names-released" ] && [ ! -e "$d/run/names-failed" ]'
done
echo silent > "$work/mode"; names; names; TD_NODNS=1 names
check "names: kept when the network's own DNS cannot help" 'claimed'
TD_NODNS=1 TD_PROTON=1 names
check "names: given to Proton VPN's DNS when that is what can help" '! claimed && [ -e "$d/run/names-released" ]'
sed -i 's/echo activated/echo deactivated/' "$d/bin/nmcli"; names
check "names: a tunnel that is off clears the notes" '[ ! -e "$d/run/names-failed" ] && [ ! -e "$d/run/names-released" ]'

# 20. the watchdog runs the names check every time, and reconnects less often while they are given back
d="$work/20"; setup "$d" 198.51.100.9:51820
printf '#!/bin/sh\necho "$1" >> "%s/enroll.calls"\n' "$d" > "$d/bin/fake-enroll"; chmod +x "$d/bin/fake-enroll"
dog() { PATH="$d/bin:$PATH" TD_HSAGE="$1" TIND_ENROLL="$d/bin/fake-enroll" TIND_WG_STATE="$d/state" TIND_WG_RUN="$d/run" TIND_WG_SETTLE=0 "$watchdog"; }
mkdir -p "$d/state" "$d/run"; echo $(( $(date +%s) - 300 )) > "$d/state/ref"; touch "$d/run/names-released"
dog 300
check "watchdog: names checked, no reconnect at 300 s while given back" 'grep -qx names "$d/enroll.calls" && ! grep -q "^connection down" "$d/nmcli.calls"'
echo $(( $(date +%s) - 700 )) > "$d/state/ref"; dog 700
check "watchdog: reconnect at 700 s" 'grep -q "^connection down" "$d/nmcli.calls"'

[ "$rc" = 0 ] && echo "wireguard: all ok" || echo "wireguard: FAILED"
exit "$rc"

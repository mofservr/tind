#!/bin/bash
# Test /usr/lib/tind/drop-debian-ublock (tind-apps 0.1.2) with faked dpkg-query, apt-get and pgrep, and check that both
# Firefox policy files install uBlock Origin from Mozilla and that nothing pulls Debian's copy in again.
set -u
cd "$(dirname "$0")/.." || exit 1
script="$PWD/packages/tind-apps/usr/lib/tind/drop-debian-ublock"
policy="$PWD/packages/tind-mozilla-config/etc/firefox/policies/policies.json"
policy2="$PWD/packages/tind-mozilla-config/usr/lib/firefox-esr/distribution/policies.json"
rc=0
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
# TU_STATUS: dpkg status abbrev ("" = unknown package); TU_SIM: extra package apt would remove; TU_FAIL=1: the real
# purge fails; TU_OPEN=1: Firefox is open. Every real purge is logged to $TU_LOG.
cat > "$work/bin/dpkg-query" <<'F'
#!/bin/sh
[ -n "${TU_STATUS:-}" ] || exit 1
printf '%s' "$TU_STATUS"
F
cat > "$work/bin/apt-get" <<'F'
#!/bin/sh
case " $* " in
    *" -s "*)
        echo "Purg webext-ublock-origin-firefox [1.67.0+dfsg-1~deb13u1]"
        [ -n "${TU_SIM:-}" ] && echo "Remv $TU_SIM [1.0]"
        exit 0 ;;
esac
echo "purge $*" >> "$TU_LOG"
[ "${TU_FAIL:-0}" = 1 ] && exit 100
exit 0
F
cat > "$work/bin/pgrep" <<'F'
#!/bin/sh
[ "${TU_OPEN:-0}" = 1 ]
F
chmod +x "$work/bin/"*
n=0
case_() { # case_ NAME EXPECT_PURGE(0/1) EXPECT_STAMP(0/1) PATTERN
    n=$((n + 1))
    local st="$work/state.$n" out purged stamp r
    export TU_LOG="$work/log.$n"; : > "$TU_LOG"
    out="$(PATH="$work/bin:$PATH" TIND_STATE_DIR="$st" TIND_FIREFOX_POLICY="${TU_POLICY:-$policy}" sh "$script")"; r=$?
    purged=0; [ -s "$TU_LOG" ] && purged=1
    stamp=0; [ -e "$st/debian-ublock-removed" ] && stamp=1
    if [ "$r" = 0 ] && [ "$purged" = "$2" ] && [ "$stamp" = "$3" ] && grep -qE "$4" <<< "${out:-<none>}"; then
        echo "ok   $1"
    else
        echo "FAIL $1 (rc $r, purged $purged, stamp $stamp: ${out:-<none>})"; rc=1
    fi
}
TU_STATUS="ii " case_ "installed: purged, stamp written" 1 1 'removed webext-ublock-origin-firefox'
TU_STATUS="" case_ "not installed: nothing done, stamp written" 0 1 '<none>'
TU_STATUS="rc " case_ "only leftovers: nothing done, stamp written" 0 1 '<none>'
TU_STATUS="ii " TU_SIM="some-app" case_ "apt would take another package: nothing removed, retried" 0 0 'also remove: some-app'
TU_STATUS="ii " TU_POLICY=/nonexistent case_ "no policy: nothing removed, retried" 0 0 'policy does not install'
TU_STATUS="ii " TU_OPEN=1 case_ "Firefox open: nothing removed, retried" 0 0 'Firefox is open'
TU_STATUS="ii " TU_FAIL=1 case_ "apt busy or failing: no stamp, retried next boot" 1 0 'try again at the next boot'
export TU_LOG="$work/log.flags"; : > "$TU_LOG"
PATH="$work/bin:$PATH" TIND_STATE_DIR="$work/s.flags" TIND_FIREFOX_POLICY="$policy" TU_STATUS="ii " sh "$script" >/dev/null
if grep -q -- '-y' "$TU_LOG" && grep -q 'DPkg::Lock::Timeout=' "$TU_LOG"; then echo "ok   purge runs with -y and a lock timeout"
else echo "FAIL purge flags: $(cat "$TU_LOG")"; rc=1; fi

for p in "$policy" "$policy2"; do
    if jq -e '.policies.ExtensionSettings["uBlock0@raymondhill.net"] | .installation_mode=="normal_installed" and (.install_url|startswith("https://addons.mozilla.org/"))' "$p" >/dev/null
    then echo "ok   uBlock Origin from Mozilla in ${p#"$PWD"/packages/}"; else echo "FAIL uBlock Origin missing in $p"; rc=1; fi
done
if cmp -s "$policy" "$policy2"; then echo "ok   both Firefox policy files are the same"; else echo "FAIL the two Firefox policy files differ"; rc=1; fi
if grep -rlE '^(Depends|Recommends|Suggests):.*webext-ublock' packages/*/DEBIAN/control || grep -rn 'webext-ublock' config/package-lists; then
    echo "FAIL something still pulls in Debian's uBlock Origin"; rc=1
else echo "ok   nothing pulls in Debian's uBlock Origin"; fi

[ "$rc" = 0 ] && echo "drop-debian-ublock: all ok" || echo "drop-debian-ublock: FAILED"
exit "$rc"

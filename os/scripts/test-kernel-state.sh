#!/bin/bash
# tind-report's kernel line (kernel-state) against made-up answers from uname and apt-cache.
set -u
cd "$(dirname "$0")/.." || exit 1
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT; rc=0
cat > "$t/uname" <<'X'
#!/bin/sh
case "$1" in -v) echo "$FAKE_V" ;; *) echo "$FAKE_R" ;; esac
X
cat > "$t/apt-cache" <<'X'
#!/bin/sh
case "$1" in
    policy) printf 'linux-image-amd64:\n  Installed: %s\n  Candidate: %s\n  Version table:\n' "$FAKE_INST" "$FAKE_CAND" ;;
    madison) for v in $FAKE_REPO; do echo "linux-image-amd64 | $v | http://deb.debian.org/debian trixie/main amd64 Packages"; done ;;
esac
X
chmod 755 "$t/uname" "$t/apt-cache"
# try NAME RUNNING INSTALLED CANDIDATE "VERSIONS IN APT" EXPECTED
try() {
    local got v="#1 SMP PREEMPT_DYNAMIC Debian $2 (2026-12-17)"
    [ "$2" != other ] || v="#1 SMP Liquorix"
    got="$(PATH="$t:$PATH" FAKE_R=7.0-x FAKE_V="$v" FAKE_INST="$3" FAKE_CAND="$4" FAKE_REPO="$5" packages/tind-desktop/usr/lib/tind/kernel-state)"
    if [ "$got" = "$6" ]; then echo "ok: $1"; else echo "FAIL: $1: $got"; rc=1; fi
}
S=6.12.122-1; O=6.12.121-1; B=7.3.4-1~bpo13+1; N=7.3.8-1~bpo13+1
try "up to date" $S $S $S "$S" "$S; up to date"
try "waits for a restart" $O $S $S "$S" "$O; $S is installed: restart to use it"
try "a new one is out" $O $O $S "$S" "$O; $S is out and comes by itself"
try "backports, behind" $B $B $N "$S $N" "$B; from backports, not in the silent updates; $N is out: sudo apt update && sudo apt upgrade"
try "backports, newest" $N $N $N "$S $N" "$N; from backports, not in the silent updates; nothing newer in apt's lists"
try "backports without its source" $B $B $B "$S" "$B; from backports, not in the silent updates; backports is not among the apt sources, so it never gets updates"
try "no kernel package" $S "(none)" $S "$S" "$S: the package linux-image-amd64 is missing, so no new kernels arrive"
try "someone else's kernel" other $S $S "$S" "7.0-x: not Debian's own kernel, so Tind does not update it"
exit $rc

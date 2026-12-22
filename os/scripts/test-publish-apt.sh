#!/bin/bash
# Test publish-apt.sh with a throwaway key: the 14-day promotion, withdrawal, fast-track, and a real
# "apt-get update" and install against the result. Needs the .deb files in os/dist (run packages/build-debs.sh).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PUB="$HERE/publish-apt.sh"
DEBS="$HERE/../dist"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
fail() { echo "TEST FAILED: $*" >&2; exit 1; }

# throwaway signing key
export GNUPGHOME="$t/gnupg"; mkdir -m 700 "$GNUPGHOME"
gpg --batch --quiet --passphrase '' --quick-generate-key "Tind Test <test@example.invalid>" ed25519 sign never 2>/dev/null
FPR="$(gpg --list-keys --with-colons | awk -F: '$1=="fpr"{print $10; exit}')"
TIND_APT_SIGNING_KEY="$(gpg --armor --export-secret-keys "$FPR")"; export TIND_APT_SIGNING_KEY
gpg --export "$FPR" > "$t/test-keyring.gpg"
unset GNUPGHOME

# a copy of the debs, plus a newer tind-branding built from the real one
mkdir -p "$t/debs1" "$t/debs2"
cp "$DEBS"/tind-*.deb "$t/debs1/"
cp "$DEBS"/tind-*.deb "$t/debs2/"
br="$(ls "$t"/debs2/tind-branding_*_all.deb)"; oldver="$(dpkg-deb -f "$br" Version)"
mkdir "$t/x"; dpkg-deb -R "$br" "$t/x"
newver="${oldver}.1"; sed -i "s/^Version: .*/Version: $newver/" "$t/x/DEBIAN/control"
rm "$br"; dpkg-deb --root-owner-group -Zxz --build "$t/x" "$t/debs2/tind-branding_${newver}_all.deb" >/dev/null

DAY=86400; T0=1792000000
run() {   # name now-offset-days debs prevdir [extra env...]
    local name="$1" off="$2" debs="$3" prev="$4"; shift 4
    local env=(TIND_APT_OUT="$t/$name" TIND_APT_DEBS="$debs" TIND_APT_NOW=$((T0 + off * DAY)) TIND_APT_WITHDRAWN="$t/WITHDRAWN")
    if [ -n "$prev" ]; then env+=(TIND_APT_PREV_DIR="$t/$prev"); else env+=(TIND_APT_FIRST_RUN=1); fi
    env "${env[@]}" "$@" bash "$PUB" > "$t/$name.log" 2>&1 || { cat "$t/$name.log"; fail "$name: publish failed"; }
}
suite_ver() {   # site suite package -> version in that suite's Packages file
    awk -v p="$3" '$1=="Package:"{c=($2==p)} c&&$1=="Version:"{print $2}' "$t/$1/dists/$2/main/binary-all/Packages"
}
expect() { [ "$1" = "$2" ] || fail "$3: expected '$2', got '$1'"; echo "ok: $3"; }
: > "$t/WITHDRAWN"

run s1 0  "$t/debs1" ""
expect "$(suite_ver s1 next tind-branding)"   "$oldver" "day 0: next has the new package"
expect "$(suite_ver s1 stable tind-branding)" ""        "day 0: stable has nothing yet"

run s2 13 "$t/debs1" s1
expect "$(suite_ver s2 stable tind-branding)" ""        "day 13: still held back"

run s3 14 "$t/debs1" s2
expect "$(suite_ver s3 stable tind-branding)" "$oldver" "day 14: promoted to stable"

run s4 20 "$t/debs2" s3
expect "$(suite_ver s4 next tind-branding)"   "$newver" "day 20: next has the newer version"
expect "$(suite_ver s4 stable tind-branding)" "$oldver" "day 20: stable keeps the proven version"
[ -f "$t/s4/pool/main/tind-branding/tind-branding_${oldver}_all.deb" ] || fail "old stable file was not carried over"

run s5 33 "$t/debs2" s4
expect "$(suite_ver s5 stable tind-branding)" "$oldver" "day 33: newer version still too young"

run s6 34 "$t/debs2" s5
expect "$(suite_ver s6 stable tind-branding)" "$newver" "day 34: newer version promoted"

echo "tind-branding $newver" > "$t/WITHDRAWN"
run s7 20 "$t/debs2" s3
expect "$(suite_ver s7 stable tind-branding)" "$oldver" "withdrawn version is never promoted"

# withdrawal rehearsal: the withdrawn version stays blocked from stable however old it gets, a fixed higher version
# replaces it and is promoted after its own 14 days. (next carries the newest version, as documented in UPDATES.md.)
run s9 20 "$t/debs2" s3
expect "$(suite_ver s9 next tind-branding)"   "$newver" "withdrawal: next still carries the bad version until a fix comes"
run s9b 40 "$t/debs2" s9
expect "$(suite_ver s9b stable tind-branding)" "$oldver" "withdrawal: still blocked on stable after 20 days on next"
newver2="${oldver}.2"; mkdir -p "$t/debs3" "$t/wd"; cp "$t"/debs1/tind-*.deb "$t/debs3/"
br3="$(ls "$t"/debs3/tind-branding_*_all.deb)"; dpkg-deb -R "$br3" "$t/wd"
sed -i "s/^Version: .*/Version: $newver2/" "$t/wd/DEBIAN/control"; rm "$br3"
dpkg-deb --root-owner-group -Zxz --build "$t/wd" "$t/debs3/tind-branding_${newver2}_all.deb" >/dev/null
run s9c 41 "$t/debs3" s9b
expect "$(suite_ver s9c next tind-branding)"   "$newver2" "withdrawal: the fixed version is on next"
expect "$(suite_ver s9c stable tind-branding)" "$oldver"  "withdrawal: the fixed version has to age first"
run s9d 55 "$t/debs3" s9c
expect "$(suite_ver s9d stable tind-branding)" "$newver2" "withdrawal: the fixed version is promoted after 14 days"
[ ! -f "$t/s9d/pool/main/tind-branding/tind-branding_${newver}_all.deb" ] || fail "the withdrawn file is still in the pool"
: > "$t/WITHDRAWN"

run s8 20 "$t/debs2" s3 TIND_APT_FAST_TRACK=1
expect "$(suite_ver s8 stable tind-branding)" "$newver" "fast-track promotes at once"

# ---- every version on its own clock: newer versions never hold back the ones before them -----------------------
mk() {   # DIR VERSION: the debs with tind-branding at VERSION
    local d; d="$(mktemp -d -p "$t")"; mkdir -p "$t/$1"; cp "$t"/debs1/tind-*.deb "$t/$1/"; rm "$t/$1"/tind-branding_*.deb
    dpkg-deb -R "$t"/debs1/tind-branding_*_all.deb "$d/x"; sed -i "s/^Version: .*/Version: $2/" "$d/x/DEBIAN/control"
    dpkg-deb --root-owner-group -Zxz --build "$d/x" "$t/$1/tind-branding_${2}_all.deb" >/dev/null
}
pool() { [ -f "$t/$1/pool/main/tind-branding/tind-branding_${2}_all.deb" ] && echo yes || echo no; }
mk v1 9.1; mk v2 9.2; mk v3 9.3; mk v4 9.4
run r0  0  "$t/v1" ""
run r5  5  "$t/v2" r0
expect "$(suite_ver r5 next tind-branding)"    "9.2" "rolling, day 5: next serves the second version only"
expect "$(pool r5 9.1)" yes                          "rolling, day 5: the first version waits in the pool"
run r10 10 "$t/v3" r5
run r14 14 "$t/v3" r10
expect "$(suite_ver r14 stable tind-branding)" "9.1" "rolling, day 14: the first version reaches stable although two newer ones came"
expect "$(suite_ver r14 next tind-branding)"   "9.3" "rolling, day 14: next stays on the newest"
run r18 18 "$t/v4" r14
expect "$(suite_ver r18 stable tind-branding)" "9.1" "rolling, day 18: stable unchanged, a fourth version arrives"
run r19 19 "$t/v4" r18
expect "$(suite_ver r19 stable tind-branding)" "9.2" "rolling, day 19: the second version, 14 days after its own start"
expect "$(pool r19 9.1)" no                          "rolling, day 19: the version stable has passed leaves the pool"
expect "$(jq -r '.first_seen | has("tind-branding_9.1")' "$t/r19/state/first-seen.json")" false "rolling, day 19: and the state"
run r40 40 "$t/v4" r19
expect "$(suite_ver r40 stable tind-branding)" "9.4" "rolling, day 40 after a gap: stable goes straight to the newest old enough"
expect "$(find "$t/r40/pool/main/tind-branding" -name '*.deb' | wc -l)" 1 "rolling, day 40: nothing left waiting"
run r25 25 "$t/v4" r19
expect "$(suite_ver r25 stable tind-branding)" "9.3" "rolling, day 25: the third version"
echo "tind-branding 9.2" > "$t/WITHDRAWN"
run rw19 19 "$t/v4" r18
expect "$(suite_ver rw19 stable tind-branding)" "9.1" "rolling, withdrawn while waiting: skipped"
expect "$(pool rw19 9.2)" no                          "rolling, withdrawn while waiting: out of the pool"
run rw24 24 "$t/v4" rw19
expect "$(suite_ver rw24 stable tind-branding)" "9.3" "rolling, withdrawn while waiting: the next one is not held back"
: > "$t/WITHDRAWN"
run rf 11 "$t/v3" r10 TIND_APT_FAST_TRACK=1
expect "$(suite_ver rf stable tind-branding)" "9.3" "rolling, fast-track: the current version"
expect "$(pool rf 9.2)" no                          "rolling, fast-track: older ones stop waiting"
cp -r "$t/r10" "$t/r10x"; cp "$t/v3"/tind-branding_*.deb "$t/r10x/pool/main/tind-branding/tind-branding_9.1_all.deb"
if TIND_APT_OUT="$t/rx" TIND_APT_DEBS="$t/v3" TIND_APT_NOW=$((T0 + 14 * DAY)) TIND_APT_PREV_DIR="$t/r10x" TIND_APT_WITHDRAWN="$t/WITHDRAWN" bash "$PUB" > "$t/rx.log" 2>&1; then fail "a waiting file with other contents was accepted"; fi
grep -q "does not match the live state" "$t/rx.log" || { cat "$t/rx.log"; fail "the wrong error for a changed waiting file"; }
echo "ok: rolling: a waiting file with other contents is refused"

# same version, different contents: refused (otherwise computers would never update)
mkdir "$t/same"; cp "$t"/debs1/tind-*.deb "$t/same/"
br1="$(ls "$t"/same/tind-branding_*_all.deb)"; mkdir "$t/z"; dpkg-deb -R "$br1" "$t/z"
mkdir -p "$t/z/usr/share/tind"; echo "changed" >> "$t/z/usr/share/tind/test-marker"; rm "$br1"
dpkg-deb --root-owner-group -Zxz --build "$t/z" "$t/same/tind-branding_${oldver}_all.deb" >/dev/null
if TIND_APT_OUT="$t/same-out" TIND_APT_DEBS="$t/same" TIND_APT_NOW=$((T0 + 5 * DAY)) TIND_APT_PREV_DIR="$t/s1" TIND_APT_WITHDRAWN="$t/WITHDRAWN" bash "$PUB" > "$t/same.log" 2>&1; then fail "changed contents with the same version were accepted"; fi
grep -q "Raise the Version" "$t/same.log" || fail "the version-bump message is missing"
echo "ok: same version with changed contents refused"
# the same package rebuilt (new .deb bytes, same contents) is fine
mkdir "$t/rebuilt"; cp "$t"/debs1/tind-*.deb "$t/rebuilt/"
br2="$(ls "$t"/rebuilt/tind-branding_*_all.deb)"; mkdir "$t/w"; dpkg-deb -R "$br2" "$t/w"; touch -d '2001-01-01' "$t/w/DEBIAN/control"
rm "$br2"; dpkg-deb --root-owner-group -Zgzip --build "$t/w" "$t/rebuilt/tind-branding_${oldver}_all.deb" >/dev/null
TIND_APT_OUT="$t/rebuilt-out" TIND_APT_DEBS="$t/rebuilt" TIND_APT_NOW=$((T0 + 5 * DAY)) TIND_APT_PREV_DIR="$t/s1" TIND_APT_WITHDRAWN="$t/WITHDRAWN" bash "$PUB" > "$t/rebuilt.log" 2>&1 || { cat "$t/rebuilt.log"; fail "an identical rebuild was refused"; }
echo "ok: identical rebuild accepted"

# a package that is not tind-* must be refused
mkdir "$t/bad"; cp "$t"/debs1/tind-branding_*.deb "$t/bad/"; mkdir "$t/y"; dpkg-deb -R "$t/bad/"tind-branding_*.deb "$t/y"
sed -i 's/^Package: .*/Package: evil-branding/' "$t/y/DEBIAN/control"; dpkg-deb --root-owner-group --build "$t/y" "$t/bad/tind-evil.deb" >/dev/null
rm "$t"/bad/tind-branding_*.deb
if TIND_APT_OUT="$t/bad-out" TIND_APT_DEBS="$t/bad" TIND_APT_FIRST_RUN=1 bash "$PUB" >/dev/null 2>&1; then fail "a non tind-* package was accepted"; fi
echo "ok: non tind-* package refused"

# ---- the old test channel (removed 9 Nov 2026): written empty, and dropped from a live state that still has it --
cp -r "$t/s1" "$t/s1t"
jq '.test = {"tind-zz-test": {version: "0.1.0~test1", sha256: "0000"}} | .test_ref = "ai-box@abc1234"' \
    "$t/s1/state/first-seen.json" > "$t/s1t/state/first-seen.json"
run t1 1 "$t/debs1" s1t
expect "$(suite_ver t1 next tind-branding)" "$oldver" "old test: next is published as usual"
[ -f "$t/t1/dists/test/InRelease" ] || fail "the empty test suite is missing"
[ -s "$t/t1/dists/test/main/binary-all/Packages" ] && fail "the test suite is not empty"
echo "ok: old test: the test suite is still written, signed and empty"
expect "$(jq -r 'has("test") or has("test_ref")' "$t/t1/state/first-seen.json")" "false" "old test: the state forgets the test channel"
[ -d "$t/t1/pool/main/tind-zz-test" ] && fail "a test-only package is still in the pool"
echo "ok: old test: nothing from the test channel stays in the pool"

# real apt against the day-34 site: signature check, then install
mkdir -p "$t/apt/state/lists/partial" "$t/apt/cache/archives/partial" "$t/apt/etc"
cat > "$t/apt/etc/tind.sources" <<EOF
Types: deb
URIs: file://$t/s6
Suites: stable
Components: main
Signed-By: $t/test-keyring.gpg
EOF
APT=(-o "Dir::Etc::sourcelist=/dev/null" -o "Dir::Etc::sourceparts=$t/apt/etc" -o "Dir::State=$t/apt/state"
     -o "Dir::State::status=/var/lib/dpkg/status" -o "Dir::Cache=$t/apt/cache" -o "Debug::NoLocking=1" -o "APT::Sandbox::User="
     -o "APT::Architectures::=amd64" -o "APT::Architectures::=i386")
apt-get "${APT[@]}" update > "$t/update.log" 2>&1 || { cat "$t/update.log"; fail "apt-get update failed"; }
tail -3 "$t/update.log"
# every Tind package is architecture "all", but apt asks for amd64 and i386 indexes too: no notice about it
if grep -qi "support architecture" "$t/update.log"; then cat "$t/update.log"; fail "apt prints the architecture notice"; fi
echo "ok: no architecture notice"
got="$(apt-cache "${APT[@]}" policy tind-branding | sed -n 's/^  Candidate: //p')"
expect "$got" "$newver" "real apt-get update verifies the signature and sees the package"

# a tampered InRelease (the signed file apt reads) must be rejected
cp -r "$t/s6" "$t/s6-bad"; sed -i 's/^Label: Tind/Label: Evil/' "$t/s6-bad/dists/stable/InRelease"
grep -q '^Label: Evil' "$t/s6-bad/dists/stable/InRelease" || fail "tamper step did not change anything"
sed -i "s#file://$t/s6#file://$t/s6-bad#" "$t/apt/etc/tind.sources"; rm -rf "$t/apt/state/lists"; mkdir -p "$t/apt/state/lists/partial"
apt-get "${APT[@]}" update > "$t/tamper.log" 2>&1 || true; cat "$t/tamper.log"
if grep -qE "BADSIG|is not signed" "$t/tamper.log"; then echo "ok: tampered InRelease rejected"; else fail "tampered InRelease was not rejected"; fi

# real apt on a computer still set to the old "Suites: next test": updates without an error and follows next
mkdir -p "$t/apt2/state/lists/partial" "$t/apt2/cache/archives/partial" "$t/apt2/etc"
cat > "$t/apt2/etc/tind.sources" <<EOF
Types: deb
URIs: file://$t/t1
Suites: next test
Components: main
Signed-By: $t/test-keyring.gpg
EOF
APT2=(-o "Dir::Etc::sourcelist=/dev/null" -o "Dir::Etc::sourceparts=$t/apt2/etc" -o "Dir::State=$t/apt2/state"
     -o "Dir::State::status=/var/lib/dpkg/status" -o "Dir::Cache=$t/apt2/cache" -o "Debug::NoLocking=1" -o "APT::Sandbox::User="
     -o "APT::Architectures::=amd64" -o "APT::Architectures::=i386")
apt-get "${APT2[@]}" update > "$t/update2.log" 2>&1 || { cat "$t/update2.log"; fail "apt-get update on next + the empty test failed"; }
if grep -qE '^(E|W):' "$t/update2.log"; then cat "$t/update2.log"; fail "apt warns on next + the empty test"; fi
expect "$(apt-cache "${APT2[@]}" policy tind-branding | sed -n 's/^  Candidate: //p')" "$oldver" "real apt: next + the empty test follows next"
echo "ALL PUBLISH TESTS PASSED"

#!/bin/bash
# Runs health-check-mac.sh against fake macOS commands (tests/stubs-mac) so the
# logic can be tested on any machine, including Linux CI runners.
# Usage: bash tests/test-mac.sh

cd "$(dirname "$0")/.." || exit 1
SCRIPT="Mac/health-check-mac.sh"
STUBS="$PWD/tests/stubs-mac"
TMP=$(mktemp -d)
PASSED=0; FAILED=0

run() {  # run with stub commands; extra env vars as arguments
    env PATH="$STUBS:$PATH" HC_ALLOW_NON_DARWIN=1 HOME="$TMP" "$@" \
        bash "$SCRIPT" -o "$TMP/report.html"
}

expect() {  # description, pattern, output
    if printf '%s\n' "$3" | grep -q -- "$2"; then
        PASSED=$((PASSED + 1))
    else
        FAILED=$((FAILED + 1)); echo "FAILED: $1 (expected: $2)"
    fi
}

out=$(run env); code=$?
expect "healthy Mac passes"          "0 failed"                        "$out"
expect "healthy Mac exit code 0"     "^0$"                             "$code"
expect "OS version detected"         "\[OK  \] macOS version: macOS 27.3 Golden Gate" "$out"
expect "uptime parsed in days"       "\[OK  \] Uptime: 2 days"         "$out"
expect "battery read"                "312 cycles"                      "$out"
expect "report written"              "Report saved"                    "$out"
[ -s "$TMP/report.html" ] && PASSED=$((PASSED + 1)) || { FAILED=$((FAILED + 1)); echo "FAILED: HTML report missing"; }
grep -q "<table>" "$TMP/report.html" && PASSED=$((PASSED + 1)) || { FAILED=$((FAILED + 1)); echo "FAILED: HTML has no table"; }

out=$(run env STUB_VER=10.9.5 STUB_NAME="Mac OS X" STUB_UPDAYS=41 STUB_NO_MP=1 STUB_SMART=Failing STUB_NODNS=1 STUB_HTTP=000); code=$?
expect "old macOS flagged"           "\[WARN\] macOS version: Mac OS X 10.9.5 Mavericks" "$out"
expect "long uptime fails"           "\[FAIL\] Uptime: 41 days"        "$out"
expect "vm_stat fallback works"      "Memory: 8% free"                 "$out"
expect "failing disk detected"       "\[FAIL\] Disk health"            "$out"
expect "DNS failure detected"        "\[FAIL\] DNS lookup"             "$out"
expect "internet failure detected"   "\[FAIL\] Internet"               "$out"
expect "failures give exit code 2"   "^2$"                             "$code"

out=$(run env STUB_UPDAYS=10 STUB_LOAD=7 STUB_MEMFREE=15 STUB_COND="Replace Soon")
expect "uptime warning"              "\[WARN\] Uptime: 10 days"        "$out"
expect "CPU warning"                 "\[WARN\] CPU load"               "$out"
expect "memory warning"              "\[WARN\] Memory: 15% free"       "$out"
expect "battery wear warning"        "\[WARN\] Battery"                "$out"

out=$(run env STUB_DISK_AVAIL=3145728)
expect "low disk space fails"        "\[FAIL\] Disk space: 3.0 GB free" "$out"

out=$(run env STUB_PINGFAIL=1)
expect "VPN/no-ping still passes"    "\[OK  \] Network: .*ignores ping" "$out"
out=$(run env STUB_PINGFAIL=1 STUB_HTTP=000)
expect "router + no internet warns"  "\[WARN\] Network" "$out"

out=$(run env STUB_DESKTOP=1 STUB_NOROUTE=1)
expect "desktop has no battery"      "No battery (desktop Mac)"        "$out"
expect "no route fails network"      "\[FAIL\] Network: No default route" "$out"

out=$(env PATH="$STUBS:$PATH" HC_ALLOW_NON_DARWIN=1 bash "$SCRIPT" --offline -o "$TMP/off.html")
if printf '%s\n' "$out" | grep -q "DNS lookup"; then FAILED=$((FAILED + 1)); echo "FAILED: --offline still ran network checks"; else PASSED=$((PASSED + 1)); fi

out=$(env PATH="$STUBS:$PATH" HC_ALLOW_NON_DARWIN=1 bash "$SCRIPT" --updates -o "$TMP/u.html")
expect "--updates lists updates"     "\[WARN\] Software updates: 1 update" "$out"

out=$(env PATH="$STUBS:$PATH" HC_ALLOW_NON_DARWIN=1 STUB_NAME='<script>' bash "$SCRIPT" --offline -o "$TMP/x.html")
grep -q "&lt;script&gt;" "$TMP/x.html" && PASSED=$((PASSED + 1)) || { FAILED=$((FAILED + 1)); echo "FAILED: HTML not escaped"; }

rm -rf "$TMP"
echo "$PASSED passed, $FAILED failed"
[ "$FAILED" -eq 0 ]

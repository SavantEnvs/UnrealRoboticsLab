#!/usr/bin/env bash
#
# mayhem/test.sh — RUNS the functional oracle (mayhem/_build/mjtest, built by build.sh with normal
# flags): MuJoCo loads mayhem/testdata/model.xml (with an <include>, tendon and muscle) and we assert the
# compiled model's counts and a simulated free-fall height against known answers.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
SRC="${SRC:-/mayhem}"
cd "$SRC"

emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

BIN="$SRC/mayhem/_build/mjtest"
[ -x "$BIN" ] || { echo "missing $BIN — build.sh did not produce it" >&2; emit_ctrf mjtest 0 1; exit 1; }

out=$("$BIN" "$SRC/mayhem/testdata/model.xml" 2>&1); echo "$out"
passed=0; failed=0
check() {  # <description> <condition exit status>
  if [ "$2" -eq 0 ]; then passed=$((passed+1)); echo "ok   $1"; else failed=$((failed+1)); echo "FAIL $1"; fi
}
# world + arm + link + box = 4 bodies; arm hinge + box free = 2 joints; 1 tendon; muscle + motor = 2 actuators;
# sites: anchor (world) + tip (from the <include>d fragment) = 2
echo "$out" | grep -qx 'nbody=4 njnt=2 ntendon=1 nu=2 nsite=2'; check "compiled model counts (include resolved)" $?
# free fall, MuJoCo's Euler step (position uses the pre-update velocity): z = 1 - g*dt^2*n(n-1)/2 = 1 - 9.81*4e-6*124750 = -3.895
echo "$out" | grep -qx 'box_z=-3.895'; check "box free-fall height after 500 steps" $?
echo "$out" | grep -qx 'time=1.000'; check "simulated time" $?
emit_ctrf mjtest "$passed" "$failed"

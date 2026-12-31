#!/usr/bin/env bash

set -euo pipefail

PKG=info.nightscout.androidaps
RUNNER="$PKG.test/app.aaps.runners.AapsTestRunner"

DEV=$(adb devices | awk '/^emulator-.*device$/ {print $1; exit}')

APK=app/build/outputs/apk/full/debug/app-full-debug.apk
TST=app/build/outputs/apk/androidTest/full/debug/app-full-debug-androidTest.apk

COVDIR=app/build/outputs/code_coverage/fullDebugAndroidTest/connected
RESULTS=acceptance-results

mkdir -p "$COVDIR" "$RESULTS"

if [ -z "$DEV" ]; then
    echo "No Android emulator found"
    exit 1
fi

echo "Using Android emulator: $DEV"

collect_results() {
    adb -s "$DEV" logcat -d -v time \
        > "$RESULTS/logcat.txt" 2>&1 || true

    if [ -d /tmp/scenarios ]; then
        cp -a /tmp/scenarios "$RESULTS/"
    fi
}

trap collect_results EXIT

echo "Installing application APK"
adb -s "$DEV" install -r -d "$APK"

echo "Installing instrumentation APK"
adb -s "$DEV" install -r -d "$TST"

adb -s "$DEV" shell pm list instrumentation |
    grep -F "$RUNNER"

adb -s "$DEV" logcat -G 16M || true
adb -s "$DEV" logcat -c || true

UI_RC=0
SCENARIO_RC=0

echo "========================================"
echo "Running Tandem UI tests"
echo "========================================"

adb -s "$DEV" shell am instrument -w -r \
    -e class app.aaps.e2e.TandemUiTest \
    -e coverage true \
    -e coverageFile "/data/data/$PKG/cov-tandem-ui.ec" \
    "$RUNNER" \
    2>&1 | tee "$RESULTS/tandem-ui.txt" || UI_RC=1

adb -s "$DEV" exec-out run-as "$PKG" \
    cat cov-tandem-ui.ec \
    > "$COVDIR/cov-tandem-ui.ec" || UI_RC=1

if ! grep -qE '^OK \([1-9][0-9]* tests?\)' \
    "$RESULTS/tandem-ui.txt"; then
    UI_RC=1
fi

if grep -qE 'FAILURES!!!|Process crashed|INSTRUMENTATION_FAILED' \
    "$RESULTS/tandem-ui.txt"; then
    UI_RC=1
fi

if [ ! -s "$COVDIR/cov-tandem-ui.ec" ]; then
    echo "Missing Tandem UI coverage"
    UI_RC=1
fi

adb -s "$DEV" logcat -d -v time \
    > "$RESULTS/tandem-ui-logcat.txt" || true

echo "========================================"
echo "Running Tandem scenario tests"
echo "========================================"

bash .github/tandem-scenario-worker.sh \
    --make-list "$DEV"

bash .github/tandem-scenario-worker.sh "$DEV" \
    2>&1 | tee "$RESULTS/scenario-worker.log" || SCENARIO_RC=1

EXPECTED=$(cat /tmp/scenarios/count)

COMPLETED=$(find /tmp/scenarios/rc \
    -type f | wc -l)

echo "Scenario items expected:  $EXPECTED"
echo "Scenario items completed: $COMPLETED"

if [ "$EXPECTED" -ne "$COMPLETED" ]; then
    echo "ERROR: Not all scenario items completed"
    SCENARIO_RC=1
fi

for file in /tmp/scenarios/rc/*; do
    [ -f "$file" ] || continue

    if [ "$(cat "$file")" != "0" ]; then
        echo "FAILED: $(basename "$file")"
        SCENARIO_RC=1
    fi
done

echo "========================================"
echo "Acceptance test summary"
echo "========================================"

cat /tmp/scenarios/summary || true

echo "UI result:       $UI_RC"
echo "Scenario result: $SCENARIO_RC"

if [ "$UI_RC" -ne 0 ] || [ "$SCENARIO_RC" -ne 0 ]; then
    echo "Tandem acceptance tests FAILED"
    exit 1
fi

echo "All Tandem acceptance tests PASSED"
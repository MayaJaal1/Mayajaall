#!/usr/bin/env bash
set -euo pipefail

results="$RUNNER_TEMP/maya-site-results.jsonl"
: > "$results"
mapfile -t sites <<< "$AUDIT_CASES"
for site in "${sites[@]}"; do
  [[ -n "$site" ]] || continue
  filter="report playback and audio for $site"
  if [[ "$site" == 'Ghostflix restriction' ]]; then
    filter='report the recorded Ghostflix restriction'
  fi
  echo "::group::$site"
  log=$(mktemp "$RUNNER_TEMP/maya-site-log.XXXXXX")
  if ! timeout 420s bash "$RUNNER_TEMP/maya-gradle-retry.sh" flutter test \
      integration_test/source_audit_test.dart -d emulator-5554 --reporter expanded \
      --plain-name "$filter" --timeout=3m \
      --dart-define=MAYA_EXTENDED_SITE_AUDIT=true \
      --dart-define=MAYA_CINEMA_TEST_REV="$GITHUB_SHA" </dev/null 2>&1 | tee "$log"; then
    echo "::warning::The Android test process ended with an error for $site."
  fi
  python3 - "$log" "$site" "$results" <<'PY'
import json
from pathlib import Path
import sys

result = None
for line in Path(sys.argv[1]).read_text(errors='replace').splitlines():
    _, marker, rest = line.partition('MAYA_SOURCE_AUDIT ')
    if marker:
        try:
            result = json.JSONDecoder().raw_decode(rest)[0]
        except ValueError:
            continue
if result is None:
    result = {'name': sys.argv[2], 'status': 'unverified',
              'reason': 'The Android test did not return a playback result.'}
with Path(sys.argv[3]).open('a') as output:
    output.write(json.dumps(result, ensure_ascii=False) + '\n')
print('MAYA_WEBSITE_RESULT ' + json.dumps(result, ensure_ascii=False))
PY
  adb -s emulator-5554 shell am force-stop com.mayajaal.online || true
  rm -f "$log"
  echo '::endgroup::'
done

{
  echo '### Android website playback results'
  echo '```jsonl'
  cat "$results"
  echo '```'
} >> "$GITHUB_STEP_SUMMARY"

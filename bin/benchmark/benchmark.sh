#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BENCHMARK="$SCRIPT_DIR/benchmark.dart"

# Verify that there are no failing benchmarks.
if ! VERIFY_OUTPUT="$(dart run "$BENCHMARK" --no-benchmark "$@")"; then
  if [[ -n "$VERIFY_OUTPUT" ]]; then
    printf '%s\n' "$VERIFY_OUTPUT" | grep -v $'\tOK$' | sed 's/^/- /' || true
  fi
  exit 1
fi

# Run all matching benchmarks in a separate process.
NAMES=()
while IFS= read -r LINE; do
  if [[ -n "$LINE" ]]; then
    NAMES+=("$LINE")
  fi
done < <(dart run "$BENCHMARK" --no-benchmark --no-verify "$@")
for NAME in "${NAMES[@]}"; do
  dart run --no-enable-asserts "$BENCHMARK" --exact --filter="$NAME" --separator=";" --no-human --confidence
  sleep 1
done

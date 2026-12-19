#!/usr/bin/env bash
# Golden renders of the chart's NetworkPolicy. It is a security object whose
# exact shape matters (WHICH peers get WHICH port), so an exit-code assert is
# not enough: each case under chart/ci/golden/ pairs <case>.values.yaml with
# the expected render <case>.yaml of templates/networkpolicy.yaml, and any
# drift fails with a diff. CI runs it on helm 3 and helm 4 alike (chart job matrix).
#
#   scripts/chart-golden.sh [chart-dir]        # assert
#   UPDATE=1 scripts/chart-golden.sh [chart-dir]  # rewrite expected files
set -uo pipefail

# Helm binary to drive: CI's chart job runs this on both majors. Locally,
# `mise exec helm@<version> -- ...` is enough; HELM takes a path to an
# executable installed outside mise.
HELM="${HELM:-helm}"

CHART_DIR="${1:-chart}"
GOLDEN_DIR="$CHART_DIR/ci/golden"
TEMPLATE="templates/networkpolicy.yaml"
fail=0

# Expected files are stored NORMALIZED: comment lines (template prose, the
# `# Source:` header) and the two labels that change on every release bump are
# dropped, so neither a comment edit nor a version bump invalidates a golden.
normalize() {
  grep -v -E '^\s*(#|helm\.sh/chart:|app\.kubernetes\.io/version:)' |
    # Helm 4 adds empty lines at EOF. Preserve any inside the manifest.
    awk 'length == 0 { pending++; next }
         { while (pending > 0) { print ""; pending-- } print }'
}

render() {
  "$HELM" template readout "$CHART_DIR" -s "$TEMPLATE" -f "$1" | normalize
}

for values in "$GOLDEN_DIR"/*.values.yaml; do
  case="$(basename "$values" .values.yaml)"
  expected="$GOLDEN_DIR/$case.yaml"
  if [ "${UPDATE:-0}" = "1" ]; then
    if render "$values" > "$expected.tmp"; then
      mv "$expected.tmp" "$expected"
      echo "updated: $case"
    else
      rm -f "$expected.tmp"
      echo "FAIL (render failed, expected file left untouched): $case"
      fail=1
    fi
    continue
  fi
  if [ ! -f "$expected" ]; then
    echo "FAIL (no expected file $expected; run with UPDATE=1 and review it): $case"
    fail=1
    continue
  fi
  if diff -u "$expected" <(render "$values"); then
    echo "ok (golden): $case"
  else
    echo "FAIL (render differs from $expected): $case"
    fail=1
  fi
done

exit "$fail"

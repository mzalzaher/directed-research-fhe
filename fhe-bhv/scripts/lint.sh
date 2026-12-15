#!/usr/bin/env bash
# ------------------------------------------------------------
# Lint every RTL module with Verilator, each one as the top.
#
#   bash scripts/lint.sh            # all modules
#   bash scripts/lint.sh decode     # just one
#
# Calls verilator_bin directly: the `verilator` Perl wrapper from
# MSYS2 fails under Git Bash (missing Pod::Usage).
# ------------------------------------------------------------

set -u
cd "$(dirname "$0")/.."

VERILATOR="${VERILATOR:-}"
if [ -z "$VERILATOR" ]; then
  for v in verilator_bin verilator_bin.exe /c/msys64/ucrt64/bin/verilator_bin.exe; do
    if command -v "$v" >/dev/null 2>&1; then VERILATOR="$v"; break; fi
  done
fi
if [ -z "$VERILATOR" ]; then
  echo "verilator_bin not found; set VERILATOR=/path/to/verilator_bin" >&2
  exit 2
fi

# Packages first (fhe_pkg, then the others, e.g. tfhe/tfhe_pkg), then the modules
FILES=(rtl/fhe_pkg.sv $(find rtl -name '*_pkg.sv' ! -name 'fhe_pkg.sv' | sort)
       $(find rtl -name '*.sv' ! -name '*_pkg.sv' | sort))

if [ $# -gt 0 ]; then
  TOPS=("$@")
else
  TOPS=($(grep -h -oE '^module +[A-Za-z_][A-Za-z0-9_]*' "${FILES[@]}" | awk '{print $2}'))
fi

fail=0
for top in "${TOPS[@]}"; do
  if out=$("$VERILATOR" --lint-only -Wall -Wno-UNUSEDPARAM -Wno-GENUNNAMED --top-module "$top" "${FILES[@]}" 2>&1); then
    echo "ok    $top"
  else
    echo "FAIL  $top"
    echo "$out" | sed 's/^/      /'
    fail=1
  fi
done

exit $fail

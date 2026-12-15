#!/usr/bin/env bash
# ------------------------------------------------------------
# Build and run one testbench with Verilator.
#
#   bash scripts/sim.sh tb_add_until_fail
#   bash scripts/sim.sh tb_bootstrap_seq
#   bash scripts/sim.sh all          # every tb_*.sv under tb/
#
# The testbench file is found anywhere under tb/ by name.
# Build output goes to build/<tb_name>/, or to $HOME/.cache/veri_build/
# when this folder's path has a space (GNU Make cannot build there).
# ------------------------------------------------------------

set -u
cd "$(dirname "$0")/.."

if [ $# -lt 1 ]; then
  echo "usage: bash scripts/sim.sh <tb_name | all>" >&2
  exit 2
fi

# Collect every file path BEFORE changing PATH: MSYS2's usr/bin has its
# own `find` that misbehaves when called from Git Bash.
# Packages first (fhe_pkg, then the others, e.g. tfhe/tfhe_pkg), then the modules
RTL=(rtl/fhe_pkg.sv $(find rtl -name '*_pkg.sv' ! -name 'fhe_pkg.sv' | sort)
     $(find rtl -name '*.sv' ! -name '*_pkg.sv' | sort))
ALL_TB=($(find tb -name 'tb_*.sv' | sort))
# Reference models for the testbenches (tb/**/ref/, not design files)
REF=($(find tb -name '*.sv' ! -name 'tb_*.sv' | sort))

if [ "$1" = "all" ]; then
  TBS=()
  for f in "${ALL_TB[@]}"; do
    name=${f##*/}
    TBS+=("${name%.sv}")
  done
else
  TBS=("$@")
fi

# GNU Make refuses directories with spaces in their path.
# Created BEFORE changing PATH, with Git Bash's own mkdir.
BUILD="build"
case "$PWD" in
  *" "*) BUILD="$HOME/.cache/veri_build" ;;
esac
for tb in "${TBS[@]}"; do
  rm -rf "$BUILD/$tb"     # fresh build: a failed run can leave stale files
  mkdir -p "$BUILD/$tb"
done

# Verilator's build calls python3; on Windows that is often the Microsoft
# Store placeholder, so point it at the real Python (found before PATH changes)
if [ -z "${PYTHON3:-}" ]; then
  for p in python3 python; do
    if "$p" -c "import sys" >/dev/null 2>&1; then
      PYTHON3="$("$p" -c "import sys; print(sys.executable.replace(chr(92), '/'))")"
      break
    fi
  done
fi

# MSYS2 toolchain: verilator_bin, g++, make
# (MSYS_ROOT, not MSYS: MSYS is a runtime setting Git Bash already uses)
MSYS_ROOT="${MSYS_ROOT:-/c/msys64}"
if [ -d "$MSYS_ROOT/ucrt64/bin" ]; then
  export PATH="$MSYS_ROOT/ucrt64/bin:$MSYS_ROOT/usr/bin:$PATH"
  export VERILATOR_ROOT="${VERILATOR_ROOT:-$MSYS_ROOT/ucrt64/share/verilator}"
fi

fail=0
for tb in "${TBS[@]}"; do
  TB_FILE=""
  for f in "${ALL_TB[@]}"; do
    if [ "${f##*/}" = "$tb.sv" ]; then TB_FILE="$f"; break; fi
  done
  if [ -z "$TB_FILE" ]; then
    echo "no file $tb.sv under tb/" >&2
    fail=1
    continue
  fi

  OBJ="$BUILD/$tb"
  echo "=== $tb  ($TB_FILE)"

  if ! verilator_bin --binary -j 0 -Wall -Wno-UNUSEDPARAM -Wno-GENUNNAMED \
         --top-module "$tb" -Mdir "$OBJ" \
         -MAKEFLAGS "PYTHON3=${PYTHON3:-python3}" \
         "${RTL[@]}" "${REF[@]}" "$TB_FILE" > "$OBJ.log" 2>&1; then
    echo "BUILD FAILED, see $OBJ.log"
    tail -20 "$OBJ.log"
    fail=1
    continue
  fi

  if ! "$OBJ/V$tb"; then
    fail=1
  fi
done

exit $fail

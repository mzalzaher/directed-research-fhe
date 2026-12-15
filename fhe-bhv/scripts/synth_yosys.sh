#!/usr/bin/env bash
# ------------------------------------------------------------
# Synthesize one module with Yosys (no Vivado needed) for a Xilinx
# 7-series FPGA, and print its resources.
#
#   bash scripts/synth_yosys.sh              # bootstrap_seq
#   bash scripts/synth_yosys.sh cmux_seq     # any module under rtl/
#   EP_LANES=4 bash scripts/synth_yosys.sh nexys_a7_top   # folded design, 4 digits per cycle
#
# Uses the OSS CAD Suite (Yosys + the yosys-slang SystemVerilog
# frontend). Looked for in $OSS_CAD, default D:/oss-cad-suite.
#
# Like the Vivado script, the module gets no I/O pins (-noiopad):
# a module such as bootstrap_seq has more port bits than an FPGA has pins.
#
# Area only: Yosys does not place and route, so there is no Fmax.
# Log and cell counts go to build/synth_yosys/<top>/.
# ------------------------------------------------------------

set -eu
cd "$(dirname "$0")/.."

TOP="${1:-bootstrap_seq}"
OSS_CAD="${OSS_CAD:-/d/oss-cad-suite}"
OUT="build/synth_yosys/$TOP"

# EP_LANES (tfhe_pkg.sv) as a define; unset = the package default (1)
DEFS=""
if [ -n "${EP_LANES:-}" ]; then
  DEFS="-D EP_LANES=$EP_LANES"
  OUT="build/synth_yosys/${TOP}_L$EP_LANES"
fi

if [ ! -x "$OSS_CAD/bin/yosys.exe" ] && [ ! -x "$OSS_CAD/bin/yosys" ]; then
  echo "no yosys under $OSS_CAD/bin; set OSS_CAD to the OSS CAD Suite folder" >&2
  exit 2
fi
export PATH="$OSS_CAD/bin:$OSS_CAD/lib:$PATH"

# Packages first (fhe_pkg, then the others), then the modules
RTL=(rtl/fhe_pkg.sv $(find rtl -name '*_pkg.sv' ! -name 'fhe_pkg.sv' | sort)
     $(find rtl -name '*.sv' ! -name '*_pkg.sv' | sort))

mkdir -p "$OUT"

yosys -q -m slang -l "$OUT/yosys.log" -p "
  read_slang $DEFS --top $TOP ${RTL[*]}
  synth_xilinx -top $TOP -family xc7 -noiopad
  tee -o $OUT/stat.txt stat
"

# Summary: add up the cell types the way Vivado's report groups them
awk -v top="$TOP" -v lanes="${EP_LANES:+, EP_LANES = $EP_LANES}" '
  $1 ~ /^[0-9]+$/ { n = $1; c = $2 }
  $2 ~ /^[0-9]+$/ && $1 !~ /^[0-9]+$/ { n = $2; c = $1 }
  c ~ /^\$?LUT[1-6]$/           { lut  += n }
  c ~ /^\$?FD[RSCP]E?$/          { ff   += n }
  c ~ /^\$?DSP48E1$/             { dsp  += n }
  c ~ /^\$?CARRY4$/              { carry += n }
  c ~ /^\$?RAMB(18|36)E1$/       { bram += n }
  { c = "" }
  END {
    printf "=== %s%s, Xilinx 7-series (Yosys synth_xilinx)\n", top, lanes
    printf "LUTs       %d\n", lut
    printf "Registers  %d\n", ff
    printf "DSP48E1    %d\n", dsp
    printf "CARRY4     %d\n", carry
    printf "BRAM       %d\n", bram
  }
' "$OUT/stat.txt"
echo "full cell list in $OUT/stat.txt, log in $OUT/yosys.log"

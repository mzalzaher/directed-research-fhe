#!/usr/bin/env bash
# ------------------------------------------------------------
# Build the Nexys A7 bitstream with Vivado: synthesis, place,
# route, bitstream, and the resources and Fmax after routing.
#
#   bash scripts/impl.sh                        # Nexys A7-100T, EP_LANES = 1
#   EP_LANES=4 bash scripts/impl.sh             # 4 digits per cycle (128 + 9 multipliers)
#   NODSP=1 bash scripts/impl.sh                # no DSP48s: multipliers in LUTs
#   PART=xc7a50ticsg324-1L bash scripts/impl.sh # Nexys A7-50T
#
# Needs vivado on PATH (source <Vivado>/settings64.sh first).
# Top: rtl/board/nexys_a7_top.sv, pins: constraints/nexys_a7.xdc.
# Output in build/impl/ (or $OUT): nexys_a7_top.bit, util.rpt,
# timing.rpt, summary.txt.
#
# The ROMs read data/tfhe/input/*.hex. Their first line is a // comment;
# copies without it go to build/impl/mem/, and the design reads those.
# ------------------------------------------------------------

set -eu
cd "$(dirname "$0")/.."

PART="${PART:-xc7a100tcsg324-1}"
EP_LANES="${EP_LANES:-1}"
NODSP="${NODSP:-0}"
OUT="${OUT:-build/impl}"
MEM="build/impl_mem"

mkdir -p "$OUT" "$MEM"
for f in data/tfhe/input/*.hex; do
  grep -v '^//' "$f" > "$MEM/$(basename "$f")"
done

vivado -mode batch -nojournal -log "$OUT/vivado.log" \
       -source scripts/impl.tcl \
       -tclargs "$PART" "$(pwd)/$MEM/" "$OUT" "$EP_LANES" "$NODSP"

#!/usr/bin/env bash
# ------------------------------------------------------------
# Synthesize one module with Vivado (out of context) and print
# its resources and estimated Fmax.
#
#   bash scripts/synth.sh                 # bootstrap_seq
#   bash scripts/synth.sh cmux_seq        # any module under rtl/
#   PART=xcvu9p-flga2104-2-i bash scripts/synth.sh
#   PERIOD=5 bash scripts/synth.sh        # target clock in ns
#
# Needs vivado on PATH (source <Vivado>/settings64.sh first).
# Reports go to build/synth/<top>/.
# ------------------------------------------------------------

set -eu
cd "$(dirname "$0")/.."

TOP="${1:-bootstrap_seq}"
PART="${PART:-xc7a200tfbg484-2}"    # free in Vivado ML Standard; use a bigger part if licensed
PERIOD="${PERIOD:-10}"              # ns: 100 MHz target

mkdir -p "build/synth/$TOP"
vivado -mode batch -nojournal -log "build/synth/$TOP/vivado.log" \
       -source scripts/synth.tcl -tclargs "$TOP" "$PART" "$PERIOD"

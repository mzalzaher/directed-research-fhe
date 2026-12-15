#!/usr/bin/env bash
# ------------------------------------------------------------
# Area / speed sweep of the Nexys A7 design: one full Vivado
# implementation (scripts/impl.sh) per EP_LANES value, with and
# without DSP48s, and one table of the results.
#
#   bash scripts/sweep.sh                         # EP_LANES 1 2 4 8, DSPs on and off
#   LANES="1 4" DSP="on" bash scripts/sweep.sh    # a subset
#
# Each run takes several minutes. Output: build/sweep/L<lanes>_dsp<on|off>/
# (the reports of each run) and build/sweep/sweep.csv (one row per run).
# A run that fails is reported and skipped.
# ------------------------------------------------------------

set -u
cd "$(dirname "$0")/.."

LANES="${LANES:-1 2 4 8}"
DSP="${DSP:-on off}"
PART="${PART:-xc7a100tcsg324-1}"
SWEEP="build/sweep"
mkdir -p "$SWEEP"

CSV="$SWEEP/sweep.csv"
echo "ep_lanes,dsp,multipliers,luts,registers,dsps,bram,wns_ns,fmax_mhz,cycles,us_per_bootstrap" > "$CSV"

for l in $LANES; do
  for d in $DSP; do
    out="$SWEEP/L${l}_dsp${d}"
    nodsp=0
    [ "$d" = "off" ] && nodsp=1
    echo "=== EP_LANES=$l, DSPs $d  ->  $out   ($(date +%H:%M:%S))"
    if OUT="$out" EP_LANES="$l" NODSP="$nodsp" PART="$PART" \
         bash scripts/impl.sh > "$out.console.txt" 2>&1; then
      tail -n 1 "$out/summary.csv" >> "$CSV"
      grep -E "^(LUTs|DSPs|WNS|Fmax|Bootstrap)" "$out/summary.txt"
    else
      echo "FAILED, see $out.console.txt"
    fi
  done
done

echo
echo "=== $CSV"
column -t -s, "$CSV" 2>/dev/null || cat "$CSV"

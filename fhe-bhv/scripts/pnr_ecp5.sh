#!/usr/bin/env bash
# ------------------------------------------------------------
# Synthesize, place and route one module on a Lattice ECP5 with the
# open-source tools (Yosys + nextpnr-ecp5), and print its resources
# and Fmax after routing.
#
#   bash scripts/pnr_ecp5.sh mod_switch      # any module under rtl/
#   NODSP=1 bash scripts/pnr_ecp5.sh keyswitch_seq    # multipliers in LUTs
#   FREQ=50 bash scripts/pnr_ecp5.sh monomial_mul     # target clock in MHz
#   EP_LANES=4 bash scripts/pnr_ecp5.sh nexys_a7_top  # folded design, 4 digits per cycle
#
# Device: LFE5U-85F, the largest ECP5 (83,640 LUT4s, 156 18x18
# multipliers). Out of context (--out-of-context): no I/O pins, so
# wide key ports are fine, as in the Vivado script.
#
# Fmax: nextpnr times register-to-register paths only, so the module
# goes inside a generated wrapper (pnr_wrap) that registers every input
# and output port. Fmax is then the module's own longest path, as if it
# sat between registers in a bigger design. The wrapper's registers are
# counted in "Registers" (unused input bits are optimized away).
#
# Uses the OSS CAD Suite in $OSS_CAD, default D:/oss-cad-suite.
# Output in build/pnr_ecp5/<top>/ (with -nodsp: <top>_nodsp/).
# ------------------------------------------------------------

set -eu
cd "$(dirname "$0")/.."

TOP="${1:-mod_switch}"
OSS_CAD="${OSS_CAD:-/d/oss-cad-suite}"
FREQ="${FREQ:-100}"
NODSP="${NODSP:-0}"

if [ ! -x "$OSS_CAD/bin/yosys.exe" ] && [ ! -x "$OSS_CAD/bin/yosys" ]; then
  echo "no yosys under $OSS_CAD/bin; set OSS_CAD to the OSS CAD Suite folder" >&2
  exit 2
fi
export PATH="$OSS_CAD/bin:$OSS_CAD/lib:$PATH"

SYNTH_OPTS=""
OUT="build/pnr_ecp5/$TOP"
if [ "$NODSP" = "1" ]; then
  SYNTH_OPTS="-nodsp"
  OUT="build/pnr_ecp5/${TOP}_nodsp"
fi

# EP_LANES (tfhe_pkg.sv) as a define; unset = the package default (1)
DEFS=""
if [ -n "${EP_LANES:-}" ]; then
  DEFS="-D EP_LANES=$EP_LANES"
  OUT="${OUT}_L$EP_LANES"
fi

# Packages first (fhe_pkg, then the others), then the modules
RTL=(rtl/fhe_pkg.sv $(find rtl -name '*_pkg.sv' ! -name 'fhe_pkg.sv' | sort)
     $(find rtl -name '*.sv' ! -name '*_pkg.sv' | sort))

mkdir -p "$OUT"

# 1. Wrapper: a register on every input and output port, so that every
#    path through the module starts and ends at a flip-flop and gets timed
#    (nextpnr times register-to-register paths only). A clk port of the
#    module gets the wrapper's clock.
yosys -q -m slang -p "
  read_slang $DEFS --top $TOP ${RTL[*]}
  tee -q -o $OUT/ports.txt portlist
"
python - "$OUT/ports.txt" "$TOP" > "$OUT/pnr_wrap.v" <<'PY'
import re, sys
ports = re.findall(r"^(input|output) \[(\d+):0\] (\w+)$", open(sys.argv[1]).read(), re.M)
top = sys.argv[2]
decl, body, conn = ["  input clk"], [], []
for d, msb, name in ports:
    w = int(msb) + 1
    if name in ("clk", "CLK100MHZ"):
        conn.append(f".{name}(clk)")
        continue
    decl.append(f"  {d} [{w-1}:0] {name}")
    body.append(f"  reg [{w-1}:0] {name}_r;")
    if d == "input":
        body.append(f"  always @(posedge clk) {name}_r <= {name};")
        conn.append(f".{name}({name}_r)")
    else:
        body.append(f"  wire [{w-1}:0] {name}_w;")
        body.append(f"  always @(posedge clk) {name}_r <= {name}_w;")
        body.append(f"  assign {name} = {name}_r;")
        conn.append(f".{name}({name}_w)")
print("module pnr_wrap (\n" + ",\n".join(decl) + "\n);")
print("\n".join(body))
print(f"  {top} dut ({', '.join(conn)});")
print("endmodule")
PY

# 2. Synthesis to ECP5 cells
yosys -q -m slang -l "$OUT/yosys.log" -p "
  read_slang $DEFS --top $TOP ${RTL[*]}
  read_verilog $OUT/pnr_wrap.v
  synth_ecp5 -top pnr_wrap $SYNTH_OPTS -json $OUT/$TOP.json
  tee -o $OUT/stat.txt stat
"

# 3. Place and route
nextpnr-ecp5 --85k --package CABGA381 --out-of-context --json "$OUT/$TOP.json" \
  --freq "$FREQ" --timing-allow-fail --seed 1 \
  --report "$OUT/report.json" --log "$OUT/nextpnr.log" -q

# 4. Summary: resources from the report, Fmax from the log
python - "$OUT" "$TOP" "$NODSP" <<'PY'
import json, re, sys
out, top, nodsp = sys.argv[1:]
rep = json.load(open(f"{out}/report.json"))
util = rep.get("utilization", {})
def used(cell):
    u = util.get(cell, {})
    return u.get("used", 0), u.get("available", 0)
log = open(f"{out}/nextpnr.log").read()
fmax = re.findall(r"Max frequency for clock\s+'([^']+)':\s*([\d.]+) MHz", log)
print(f"=== {top}, ECP5 LFE5U-85F (Yosys + nextpnr, {'no DSPs' if nodsp == '1' else 'DSPs allowed'})")
for name, cell in [("LUT4", "TRELLIS_COMB"), ("Registers", "TRELLIS_FF"),
                   ("MULT18X18D", "MULT18X18D"), ("BRAM (DP16KD)", "DP16KD")]:
    u, a = used(cell)
    note = "   (with the wrapper's port registers)" if cell == "TRELLIS_FF" else ""
    print(f"{name:18s} {u:7d} / {a}{note}")
if fmax:
    print(f"Fmax               {fmax[-1][1]} MHz (after routing)")
else:
    print("no timing found in the log")
PY
echo "log in $OUT/nextpnr.log, report in $OUT/report.json"

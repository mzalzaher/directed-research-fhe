# ------------------------------------------------------------
# Vivado synthesis of one module, out of context.
#
# Run through scripts/synth.sh, which passes:  top  part  period_ns
#
# Out of context: the module is synthesized as a block inside a bigger
# design, so its ports get no pins. bootstrap_seq.sv has wide key-row
# ports (one GLWE row and one LWE row), more pins than the board has.
#
# Writes to build/synth/<top>/:
#   util.rpt     LUTs, flip-flops, DSPs, BRAMs
#   timing.rpt   estimated timing (no routing yet, so Fmax is optimistic;
#                for a combinational module, the longest input-to-output path)
# and prints a short summary.
# ------------------------------------------------------------

lassign $argv top part period

set out build/synth/$top
file mkdir $out

# Packages first (fhe_pkg, then the others), then every module
set pkgs [lsort [glob rtl/*_pkg.sv rtl/*/*_pkg.sv]]
set mods {}
foreach f [lsort [glob rtl/*.sv rtl/*/*.sv]] {
  if {[lsearch -exact $pkgs $f] < 0} { lappend mods $f }
}
read_verilog -sv [concat $pkgs $mods]

synth_design -top $top -part $part -mode out_of_context

if {[llength [get_ports -quiet clk]] > 0} {
  create_clock -period $period -name clk [get_ports clk]
}

report_utilization    -file $out/util.rpt
report_timing_summary -file $out/timing.rpt

# Summary: resources and estimated Fmax
puts ""
puts "=== $top on $part, target clock $period ns"
foreach {label pattern} {
  "LUTs      " {CLB LUTs|Slice LUTs}
  "Registers " {CLB Registers|Slice Registers}
  "DSPs      " {DSPs}
  "BRAM tiles" {Block RAM Tile}
} {
  foreach line [split [report_utilization -return_string] "\n"] {
    set re [format {^\|\s*(%s)\*?\s*\|\s*(\d+)} $pattern]
    if {[regexp $re $line -> name used]} {
      puts "$label $used"
      break
    }
  }
}

# A clocked module: Fmax from the worst slack on the clock. A purely
# combinational module has no clock, so its paths have no slack; then
# the longest input-to-output delay says how fast it could be clocked
# with registers on both sides.
set path [get_timing_paths -max_paths 1 -setup]
set wns  ""
if {[llength $path] > 0} {
  set wns [get_property SLACK $path]
}
if {$wns ne "" && $wns ne "inf"} {
  set fmax [expr {1000.0 / ($period - $wns)}]
  puts [format "WNS        %.3f ns" $wns]
  puts [format "Fmax est.  %.1f MHz  (before routing)" $fmax]
} else {
  set path [get_timing_paths -max_paths 1 -from [all_inputs] -to [all_outputs]]
  if {[llength $path] > 0} {
    set delay [get_property DATAPATH_DELAY $path]
    puts [format "Longest path %.3f ns, input to output (combinational module)" $delay]
    puts [format "Fmax est.  %.1f MHz  between registers (before routing)" [expr {1000.0 / $delay}]]
  } else {
    puts "no timing paths found"
  }
}
puts "reports in $out/"

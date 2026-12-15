# ------------------------------------------------------------
# Vivado implementation of the Nexys A7 top level, down to a bitstream.
#
# Run through scripts/impl.sh, which passes:
#   part  mem_dir  out  ep_lanes  nodsp
#   mem_dir:  the .hex files for the ROMs, without comment lines
#   ep_lanes: digits per cycle in the external product (sets EP_LANES)
#   nodsp:    1 = no DSP48s (synth_design -max_dsp 0)
#
# Writes to out (build/impl/ by default):
#   nexys_a7_top.bit   the bitstream
#   util.rpt           LUTs, flip-flops, DSPs, BRAMs after routing
#   timing.rpt         timing after routing
#   summary.txt        the short summary printed at the end
# ------------------------------------------------------------

lassign $argv part mem_dir out ep_lanes nodsp
if {$out      eq ""} { set out build/impl }
if {$ep_lanes eq ""} { set ep_lanes 1 }
if {$nodsp    eq ""} { set nodsp 0 }

set top    nexys_a7_top
# clock cycles per bootstrap at TINY (bootstrap_seq.sv):
#   2 + n * (5 + 8N / EP_LANES) + KS_ROWS + 3, with n = 8, N = 16, KS_ROWS = 64
#   (5 and 3: the external product and the key switch each have a pipeline
#   stage after their multipliers)
set cycles [expr {2 + 8 * (5 + 128 / $ep_lanes) + 64 + 3}]
set mults  [expr {32 * $ep_lanes + 9}]
file mkdir $out

# Packages first (fhe_pkg, then the others), then every module
set pkgs [lsort [glob rtl/*_pkg.sv rtl/*/*_pkg.sv]]
set mods {}
foreach f [lsort [glob rtl/*.sv rtl/*/*.sv]] {
  if {[lsearch -exact $pkgs $f] < 0} { lappend mods $f }
}
read_verilog -sv [concat $pkgs $mods]
read_xdc constraints/nexys_a7.xdc

set synth_opts [list -verilog_define EP_LANES=$ep_lanes]
if {$nodsp} { lappend synth_opts -max_dsp 0 }
synth_design -top $top -part $part -generic "DATA_DIR=\"$mem_dir\"" {*}$synth_opts
opt_design
place_design
phys_opt_design
route_design

report_utilization    -file $out/util.rpt
report_timing_summary -file $out/timing.rpt
write_bitstream -force $out/$top.bit

# Summary: resources, Fmax after routing, time per bootstrap
set lines {}
set used  {}
lappend lines "=== $top on $part, after routing"
lappend lines [format "EP_LANES   %d (%d multipliers), DSPs %s" $ep_lanes $mults \
                 [expr {$nodsp ? "off" : "allowed (use_dsp)"}]]
foreach {label pattern} {
  "LUTs      " {Slice LUTs}
  "Registers " {Slice Registers}
  "DSPs      " {DSPs}
  "BRAM tiles" {Block RAM Tile}
} {
  # row: | name | used | fixed | (prohibited, newer Vivado) | available | util% |
  foreach line [split [report_utilization -return_string] "\n"] {
    if {[regexp [format {^\|\s*(%s)\*?\s*\|(.*)$} $pattern] $line -> name rest]} {
      set nums [regexp -all -inline {\d+(?:\.\d+)?} $rest]
      lappend lines "$label [lindex $nums 0] / [lindex $nums end-1]"
      lappend used [lindex $nums 0]
      break
    }
  }
}
set period [get_property PERIOD [get_clocks sys_clk_pin]]
set wns    [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set fmax   [expr {1000.0 / ($period - $wns)}]
lappend lines [format "WNS        %.3f ns at %.1f ns (%s)" $wns $period \
                 [expr {$wns >= 0 ? "timing met" : "TIMING FAILED: do not run at 100 MHz"}]]
lappend lines [format "Fmax       %.1f MHz (after routing)" $fmax]
lappend lines [format "Bootstrap  %d cycles = %.2f us at 100 MHz, %.2f us at Fmax" \
                 $cycles [expr {$cycles / 100.0}] [expr {$cycles / $fmax}]]
lappend lines "bitstream  $out/$top.bit"

set fd [open $out/summary.txt w]
foreach l $lines { puts $l; puts $fd $l }
close $fd

# The same as one CSV row (scripts/sweep.sh collects them)
set fd [open $out/summary.csv w]
puts $fd "ep_lanes,dsp,multipliers,luts,registers,dsps,bram,wns_ns,fmax_mhz,cycles,us_per_bootstrap"
puts $fd [format "%d,%s,%d,%s,%.3f,%.1f,%d,%.2f" $ep_lanes [expr {$nodsp ? "off" : "on"}] $mults \
            [join $used ","] $wns $fmax $cycles [expr {$cycles / $fmax}]]
close $fd

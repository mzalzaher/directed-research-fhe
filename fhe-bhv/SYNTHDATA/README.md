# Synthesis data: TFHE hardware at TINY parameters

Results for the RTL in `rtl/tfhe/` at TINY parameters (n = 8, N = 16, q = 2^16,
PBS and key switch: 4 levels, base 16). Sections 1 and 2 come from the open-source
tools (OSS CAD Suite: Yosys + yosys-slang, nextpnr-ecp5; 2026-12-05), section 3 from
Vivado 2020.2 on a remote workstation (2026-12-06).

- `xilinx_yosys/<module>.stat.txt`: Yosys `synth_xilinx` cell counts (area only)
- `ecp5_nextpnr/<module>.report.json`: nextpnr-ecp5 utilization and Fmax after routing
- `xilinx_vivado/<module>.util.rpt`, `.timing.rpt`: Vivado synthesis reports
- `sweep_vivado/`: Vivado place and route of the board design, `EP_LANES` sweep (section 6)
- `results.csv`: all tables below in one file

Reproduce from `fhe-bhv/`:

```bash
bash scripts/synth_yosys.sh <module>              # Xilinx 7-series area
bash scripts/pnr_ecp5.sh <module>                 # ECP5 place and route, Fmax
NODSP=1 bash scripts/pnr_ecp5.sh <module>         # same, multipliers in LUTs
```

## 1. Area on Xilinx 7-series (Yosys `synth_xilinx`, no place and route)

| Module | LUTs | INV | Registers | DSP48E1 | CARRY4 |
|---|---:|---:|---:|---:|---:|
| `mod_switch` | 9 | 0 | 0 | 0 | 18 |
| `decompose` (one coefficient) | 5 | 0 | 0 | 0 | 5 |
| `decompose_poly` | 80 | 0 | 0 | 0 | 80 |
| `monomial_mul` | 1,117 | 20 | 0 | 0 | 70 |
| `poly_add_q` | 256 | 0 | 0 | 0 | 64 |
| `poly_sub_q` | 272 | 0 | 0 | 0 | 64 |
| `sample_extract` | 0 | 240 | 0 | 0 | 60 |
| `poly_mul_digit` | 2,678 | 0 | 0 | 256 | 60 |
| `keyswitch` | 1,726 | 128 | 0 | 576 | 116 |
| `external_product` | 42,979 | 11 | 0 | 4,096 | 1,120 |
| `cmux` | 45,886 | 52 | 0 | 4,096 | 1,382 |
| `blind_rotate` | 63,704 | 230 | 519 | 4,096 | 1,461 |
| **`bootstrap`** | **65,430** | 598 | **710** | **4,672** | 1,655 |

- Every digit × coefficient product gets its own DSP48E1: 256 per `poly_mul_digit`,
  16 of them in `external_product` (4,096), plus 576 in `keyswitch`.
- `blind_rotate` is `cmux` + the bsk multiplexer (8 GGSWs → 1) + the 512-bit
  accumulator register. `bootstrap` adds `keyswitch` and the in/out registers.
- For scale: an Artix-7 `xc7a200t` has 740 DSPs and 134k LUTs, so the bootstrap
  needs ~6× its DSPs.

## 2. Fmax after place and route on ECP5 (Yosys `synth_ecp5` + `nextpnr-ecp5`)

Device: LFE5U-85F (83,640 LUT4s, 156 MULT18X18D), the largest ECP5, out of context.
nextpnr times register-to-register paths only, so `pnr_ecp5.sh` puts each module
inside a generated wrapper that registers every input and output port: the Fmax is
the module's own longest path, as if it sat between registers. Register counts
include those wrapper registers.

| Module | LUT4 | Registers (with wrapper) | MULT18X18D | Fmax (MHz) | Critical path (ns) |
|---|---:|---:|---:|---:|---:|
| `mod_switch` | 90 | 99 | 0 | 374.5 | 2.7 |
| `decompose` | 26 | 32 | 0 | 143.9 | 6.9 |
| `decompose_poly` | 416 | 512 | 0 | 128.0 | 7.8 |
| `monomial_mul` | 2,257 | 517 | 0 | 101.6 | 9.8 |
| `poly_add_q` | 320 | 768 | 0 | 320.9 | 3.1 |
| `poly_sub_q` | 320 | 768 | 0 | 322.8 | 3.1 |
| `sample_extract` | 300 | 544 | 0 | 322.5 | 3.1 |
| `poly_mul_digit`, DSPs | — | — | 256 / 156 | does not fit | — |
| `poly_mul_digit`, `NODSP=1` | 53,781 (64%) | 576 | 0 | ~27.8, placement estimate | ~36 |
| `keyswitch`, `NODSP=1` | 135,172 (161%) | — | 0 | does not fit | — |
| `external_product` and up | — | — | ≥ 4,096 | does not fit | — |

- `poly_mul_digit` without DSPs: placement fits, but routing (232k connections,
  64% full) was stopped after ~11 minutes with ~200k left and barely moving. The
  27.8 MHz is nextpnr's estimate after placement, before routing; routed it would
  be slower.
- Why so many LUTs: the RTL sign-extends each 4-bit digit to 16 bits before the
  multiply, so without DSPs the tools build a full 16 × 16 multiplier (low half)
  instead of 4 × 16. Each product costs ~210 LUT4s here (with its share of the
  adder tree); a real 4 × 16 product is just three 16-bit additions. A DSP hides this; LUTs don't.
- Slowest pieces of one blind-rotation step: `poly_mul_digit` (~36 ns), then
  `monomial_mul` (9.8 ns) and `decompose_poly` (7.8 ns). The current `cmux` does
  all of them, plus the adder tree, in one clock cycle, so a whole step would run
  well below 28 MHz on ECP5. Pipelining the step and shrinking the multiply are
  the two obvious ways up.

## 3. Vivado on Xilinx Artix-7 (synthesis only, out of context)

Vivado 2020.2 (lin64), part `xc7a200tfbg484-2` (134,600 LUTs, 740 DSP48E1),
10 ns target, run 2026-12-06 on the remote workstation with `scripts/synth.sh`.
Reports in `xilinx_vivado/<module>.util.rpt` and `.timing.rpt`.

| Module | LUTs | Registers | DSP48E1 | BRAM | Fmax estimate (before routing) |
|---|---:|---:|---:|---:|---:|
| `poly_mul_digit` | 1,680 | 0 | 312 | 0 | — (script bug, fixed since) |
| **`bootstrap`** | **431,559 (321%)** | 758 | **740 (100%)** | 0 | **23.4 MHz** (WNS −32.75 ns) |

- **Vivado stops at the chip's 740 DSPs** and builds the other ~3,900 products
  out of LUTs: 431,559 LUTs, 3.2× what the chip has. Yosys, which doesn't know the
  chip's limits, used 4,672 DSPs and 65k LUTs (section 1). Both describe one design:
  every product as a DSP, or as ~100 LUTs once DSPs run out.
- **Critical path, 42.7 ns, 47 logic levels**: from `a_ms_r[7]` (the mod-switched
  mask) through the step multiplexer and `monomial_mul`, `poly_sub_q`, the digit
  split, one product, a **cascade of 15 DSP48E1s** (Vivado chains the 16-term sum
  of `poly_mul_digit` through the DSP post-adders), the 8-row adder tree and the
  final add, into the accumulator `acc_b`. That is one whole CMux step in one cycle.
- **Time per bootstrap** if it fit: 11 cycles / 23.4 MHz ≈ **470 ns** (before
  routing; on a chip this full, routing would lower the Fmax). It doesn't fit an
  xc7a200t: it needs ~3× the LUTs.
- `poly_mul_digit` on its own: 312 DSPs for 256 products plus 1,680 LUTs, where Yosys
  used 256 DSPs and 2,678 LUTs. Vivado moves part of the adder tree into DSPs. That
  run used the old `synth.tcl`, which had no Fmax for combinational modules.

## 4. The clocked bootstrap on the Nexys A7 (Yosys, area only)

`rtl/board/nexys_a7_top.sv`: `bootstrap_seq` with `EP_LANES = 1` (32 multipliers in
the external product, 9 in the key switch), the keys and the 10 test cases in ROM, and
the board logic. Same bit-exact results, 1,124 cycles per bootstrap instead of 11.
Yosys `synth_xilinx` (2026-12-06), against the Nexys A7-100T's XC7A100T:

| | Fully parallel `bootstrap` | Board design (`nexys_a7_top`) | XC7A100T has |
|---|---:|---:|---:|
| LUTs | 65,430 | **8,823** (+287 INV) | 63,400 |
| Registers | 710 | 3,127 | 126,800 |
| DSP48E1 | 4,672 | **41** | 240 |
| CARRY4 | 1,655 | 784 | — |
| BRAM | 0 | 0 (ROMs in LUTs) | 135 |
| Cycles per bootstrap | 11 | 1,124 | |

About 14% of the LUTs and 17% of the DSPs; it would also fit the Nexys A7-50T (32,600
LUTs, 120 DSPs). Compared with the parallel design: 7.4× fewer LUTs and 114× fewer
DSPs for 102× the cycles. More registers, because the folded design keeps the digits,
the shifted key row and the accumulators in registers between cycles.

## 5. The board design after place and route (Vivado)

`scripts/impl.sh` on the remote workstation (2026-12-06), Vivado 2020.2, Nexys A7-100T
part `xc7a100tcsg324-1`, 10 ns (100 MHz) clock. Reports in
`xilinx_vivado/nexys_a7_top.impl_*`.

| | After routing | XC7A100T has |
|---|---:|---:|
| LUTs | 10,501 (16.6%) | 63,400 |
| Registers | 3,155 (2.5%) | 126,800 |
| DSP48E1 | **0** | 240 |
| BRAM | 0 | 135 |
| Slices | 2,878 (18.2%) | 15,850 |
| WNS at 10 ns | **−3.066 ns: timing failed** (666 failing endpoints) | |
| **Fmax** | **76.5 MHz** | |
| Bootstrap | 1,124 cycles = **14.7 µs at 76.5 MHz** | |

- **First routed Fmax of a whole bootstrap**, on a real board's chip. It misses
  100 MHz, so the bitstream must not run on the board's 100 MHz clock as it is.
- **Vivado put no multiplier in a DSP**: the 41 small 4 × 17 multiplies are all in LUTs
  (Yosys used 41 DSPs). Vivado keeps multiplies this small in LUTs unless told
  otherwise.
- **Critical path (12.8 ns, 15 logic levels, 67% routing)**, inside
  `external_product_seq`: the digit counter `i` → the 128-to-1 multiplexer that picks
  this cycle's digit out of all 8 × 16 → the 4 × 17 multiply in LUTs → the add into
  the accumulator. The other stages have slack: e.g. diff → digit split was met with
  0.056 ns to spare.
- The key switch's accumulators (`ks/a_acc`) are the pins Vivado found tightest on
  setup and hold together; the same pattern (a 64-to-1 digit multiplexer before the
  multiply).
- Compared with the fully parallel design (Vivado synthesis only on an `xc7a200t`,
  section 3): 431,559 LUTs and 740 DSPs at an estimated 23.4 MHz, 11 cycles
  (≈ 470 ns, if it fit) → 10,501 LUTs, no DSPs, 76.5 MHz routed, 1,124 cycles
  (14.7 µs). 41× fewer LUTs, 31× slower per bootstrap.

## 6. Path fix, DSPs and the EP_LANES sweep (Vivado, after routing)

After the run in section 5 the RTL changed (bit-exact, all testbenches pass at
`EP_LANES` = 1, 2, 4, 8, 16):

- The digits come from a shift register in the order they are used, so the
  multipliers read fixed places: the 128-to-1 (external product) and 64-to-1
  (key switch) multiplexers on the critical path are gone.
- `(* use_dsp = "yes" *)` on the multiply-add results, so Vivado may put the
  multipliers into DSP48s.

`scripts/sweep.sh` on the remote workstation (2026-12-07), Vivado 2020.2, Nexys A7-100T
part `xc7a100tcsg324-1`, 10 ns clock: the board design `nexys_a7_top` for each
`EP_LANES`, with DSPs allowed and with none (`-max_dsp 0`). Reports (no bitstreams)
in `sweep_vivado/`: `sweep.csv`, `sweep.txt`, and per run `L<n>_dsp<on|off>_*`.

| `EP_LANES` | DSPs | Multipliers | LUTs | Registers | DSP48E1 | WNS at 10 ns | Fmax | Cycles | **Bootstrap** |
|---:|:---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | on  | 41  | 9,183  | 3,491 | 41  | −2.291 ns  | 81.4 MHz | 1,124 | 13.82 µs |
| 1 | off | 41  | 10,507 | 3,167 | 0   | −0.353 ns  | 96.6 MHz | 1,124 | 11.64 µs |
| 2 | on  | 73  | 9,394  | 3,456 | 73  | −2.273 ns  | 81.5 MHz | 612   | 7.51 µs |
| 2 | off | 73  | 12,717 | 3,186 | 0   | −0.295 ns  | 97.1 MHz | 612   | 6.30 µs |
| 4 | on  | 137 | 10,304 | 3,388 | 127 | −6.118 ns  | 62.0 MHz | 356   | 5.74 µs |
| 4 | off | 137 | 17,114 | 3,240 | 0   | −2.436 ns  | 80.4 MHz | 356   | 4.43 µs |
| 8 | on  | 265 | 16,442 | 3,673 | 199 | −11.652 ns | 46.2 MHz | 228   | 4.94 µs |
| 8 | off | 265 | 25,795 | 3,386 | 0   | −7.049 ns  | 58.7 MHz | 228   | **3.89 µs** |

The XC7A100T has 63,400 LUTs and 240 DSP48E1s. No run uses BRAM.

- **The path fix alone** (1 lane, no DSPs, against section 5): the same area
  (10,507 against 10,501 LUTs), the clock 76.5 → 96.6 MHz, the bootstrap
  14.7 → 11.6 µs. It now misses 100 MHz by only 0.35 ns.
- **More lanes: fewer cycles, a slower clock, a faster bootstrap.** Without DSPs:
  11.6 → 6.3 → 4.4 → 3.9 µs for 1, 2, 4, 8 lanes, while the LUTs grow
  10.5k → 12.7k → 17.1k → 25.8k (17% → 41% of the chip). Each doubling halves the
  cycles, but the clock falls (97 → 59 MHz), so the gain shrinks: 1.8×, 1.4×, 1.1×.
- **DSPs make it slower at every lane count** (81 against 97 MHz at 1 lane, 46 against
  59 MHz at 8 lanes), and save LUTs (16.4k against 25.8k at 8 lanes). The multiplies are
  small (a 4-bit digit times a 16-bit coefficient): in LUTs they are a few logic levels.
  A DSP48E1 used without its internal pipeline registers (no MREG/PREG, because the
  RTL multiplies and adds in the same cycle) adds about 4 ns, and Vivado chained the
  lanes' DSPs through the cascade (`PCIN + A*B`, see `vivado.log`), so the DSP delay
  adds up along the lanes.
- Vivado did not put every multiplier in a DSP: 127 of 137 at 4 lanes, 199 of 265 at 8.
- **Area × time** (LUTs × µs, lower is better): no DSPs 122k, 80k, 76k, 100k for
  1, 2, 4, 8 lanes; with DSPs 127k, 71k, 59k, 81k (plus the DSPs). 2 to 4 lanes is
  the sweet spot; 8 lanes is the fastest but costs more area per bootstrap.
- **Critical paths** (first path in each `timing.rpt`):
  - 1 and 2 lanes: **the key switch.** Key row index `ks/t` → address arithmetic →
    key switching key ROM read (LUTs) → multiply → `a_acc`. 10.3 ns without DSPs
    (14 levels, 59% routing), 12.3 ns with.
  - 4 and 8 lanes: **the external product.** Digit (or shifted key) register →
    multipliers → the sum of the lanes → `acc`. The sum is a ripple of CARRY4s that grows
    with the lanes: 9 at 4 lanes, 13 to 15 at 8. 12.4 ns (4 lanes) and 16.9 ns (8
    lanes) without DSPs, 16.1 and 21.5 ns with.
  - The ECP5 runs (section 7) found the same two paths, so their trade-off shape holds;
    the Artix-7 is 1.4 to 1.7× faster in absolute terms.
- **No run meets 100 MHz**, so none of these bitstreams should run on the board's
  100 MHz clock as they are. 1 and 2 lanes without DSPs are 0.3 ns away.
- **Next fixes:** register the key ROM read one cycle ahead (1 and 2 lanes should then
  meet 100 MHz); an adder tree, or a register between the multiply and the sum, for
  the lanes (that register also lets Vivado use the DSPs' internal pipeline).

## 7. EP_LANES sweep with the open-source tools (no Vivado)

The board design `nexys_a7_top` after the path fix (digits in shift registers,
`use_dsp`), built for each `EP_LANES` with the OSS CAD Suite on 2026-12-07, while
the Vivado workstation was down. Same RTL as the Vivado sweep in section 6, which has now run.
Files in `sweep_open/`.

```bash
EP_LANES=4 bash scripts/synth_yosys.sh nexys_a7_top   # Xilinx 7-series area
EP_LANES=4 bash scripts/pnr_ecp5.sh nexys_a7_top      # ECP5 place and route, Fmax
```

**Xilinx 7-series area (Yosys `synth_xilinx`, no place and route, no timing):**

| `EP_LANES` | LUTs | INV | Registers | DSP48E1 | CARRY4 | Cycles per bootstrap |
|---:|---:|---:|---:|---:|---:|---:|
| 1 | 8,720 | 287 | 3,127 | 41 | 784 | 1,124 |
| 2 | 8,771 | 319 | 3,127 | 73 | 800 | 612 |
| 4 | 8,606 | 386 | 3,126 | 137 | 831 | 356 |
| 8 | 8,709 | 522 | 3,125 | 265 (> 240 on the XC7A100T) | 895 | 228 |

**Lattice ECP5 LFE5U-85F, after place and route (Yosys `synth_ecp5` + nextpnr-ecp5,
out of context, register wrapper on the ports):**

| `EP_LANES` | LUT4 | MULT18X18D | Fmax | Critical path | Time per bootstrap |
|---:|---:|---:|---:|---:|---:|
| 1 | 13,802 (17%) | 41 / 156 | 57.2 MHz | 17.5 ns | **19.6 µs** |
| 2 | 14,821 (18%) | 73 / 156 | 53.8 MHz | 18.6 ns | **11.4 µs** |
| 4 | 16,941 (20%) | 137 / 156 | 44.4 MHz | 22.6 ns | **8.0 µs** |
| 8 | — | 265 / 156 | does not fit | — | (228 cycles) |

- **The area/speed trade-off:** each doubling of `EP_LANES` doubles the multipliers
  and roughly halves the cycles. The clock drops a little (57 → 44 MHz), but the time
  per bootstrap still falls: 19.6 → 11.4 → 8.0 µs. At 7-series the LUT count hardly
  moves, because the multipliers are DSPs; most LUTs are the key ROMs and the control.
- **Critical path, `EP_LANES` = 1 and 2: the key switch.** Key row index register →
  address arithmetic → key switching key ROM read (in LUTs) → multiplier → subtract into
  `a_acc`. The ROM is read in the same cycle as the multiply. 8.0 ns logic, 9.5 ns
  routing at `EP_LANES` = 1.
- **Critical path, `EP_LANES` = 4: the external product.** Digit register → 4 multipliers
  → the 4-term sum into the accumulator. It grows with the lanes (6.5 ns logic, 16.1 ns
  routing: the 137 multipliers are spread over the chip).
- **Next fixes:** register the key ROM outputs (read the next row one cycle ahead), and
  pipeline the multiply-accumulate (multiply in one cycle, add in the next) or use an
  adder tree across the lanes.
- These are ECP5 numbers, a slower low-cost family, so the absolute Fmax on the Nexys
  A7's Artix-7 will differ (for scale: the old RTL routed at 76.5 MHz in Vivado,
  section 5). Use them for the shape of the trade-off; the Vivado sweep (section 6)
  gives the Nexys A7 numbers, and agrees with the shape and the critical paths.

## 8. Key rows read ahead, lane sum pipelined (open-source tools)

Two RTL changes for 100 MHz, measured the same way as section 7 (2026-12-08; files in
`sweep_open_pipelined/`), both bit for bit (every testbench passes at `EP_LANES` =
1, 2, 4, 8, 16):

1. **Key ROM reads registered.** `keyswitch_seq` registers the key switching key row
   (`row_r`) and asks for the next one a cycle ahead (`ksk_idx` is a register), so the
   ROM read and the multiply get a clock cycle each. No cycle added: row 0 is read
   while idle. `external_product_seq`'s `row_idx` is now a register too (it was
   `r + 1` in the last cycle of a row, logic before the ROM).
2. **Lane sum pipelined.** `external_product_seq` registers its products (stage 1,
   also the DSP48's own product register), then adds them per coefficient with an
   adder tree over the lanes (log2 `EP_LANES` levels instead of a chain of
   `EP_LANES` adders) into the accumulator (stage 2). One more cycle per external
   product, 8 more per bootstrap: `2 + 8·(5 + 128/EP_LANES) + 66`.

| `EP_LANES` | Cycles before → after | ECP5 Fmax before → after | ECP5 µs per bootstrap before → after | µs at 100 MHz (after) | 7-series LUTs (Yosys) before → after | DSP48E1 |
|---:|---:|---:|---:|---:|---:|---:|
| 1 | 1,124 → 1,132 | 57.2 → **71.1 MHz** | 19.6 → **15.9** | 11.3 | 8,720 → 9,337 | 41 |
| 2 | 612 → 620 | 53.8 → **70.3 MHz** | 11.4 → **8.8** | 6.2 | 8,771 → 9,945 | 73 |
| 4 | 356 → 364 | 44.4 → **62.1 MHz** | 8.0 → **5.9** | 3.6 | 8,606 → 10,412 | 137 |
| 8 | 228 → 236 | does not fit | — | 2.4 | 8,709 → 11,978 | 265 (> 240) |

ECP5 LUT4 after: 13,802 / 14,838 / 16,806 at 1 / 2 / 4 lanes. Yosys registers stay
at about 3,140: it packs the new product registers into the DSP48s (MREG) and the
key row register into their input registers.

- **The key switch is off the critical path at 1 and 2 lanes.** The new critical
  path at 1 and 2 lanes is the CMux's first step: ACC (or the shift `e`) → rotate by
  X^e → subtract → `diff` register, 3.6-3.8 ns logic and 10.4 ns routing on the ECP5.
- **At 4 lanes the critical path is the key switch's multiply-subtract** (digit →
  ECP5 multiplier → `a_acc`, 6.0 ns logic, 10.1 ns routing), no longer the lane sum.
  The same path exists at 1 and 2 lanes but placed shorter.
- **Cost:** 8 cycles per bootstrap (0.7% at 1 lane, 3.5% at 8) and LUTs: the lane
  sum used to be folded into the DSP48s' post-adders as a chain; the adder tree is in
  LUTs and carry chains (+600 LUTs at 1 lane, +3,300 at 8 in Yosys).
- Vivado on the Nexys A7 is still to be run (per-lane zips
  `fhe-bhv-L{1,2,4,8}.zip`). Section 6's critical paths (key switch 10.3 ns at 1 and
  2 lanes, lane sum 12.4 / 16.9 ns at 4 and 8) are the ones these changes cut.
- If the CMux's rotate-subtract or the key switch multiply ends up critical in Vivado:
  the shift `e` can be decoded a cycle earlier, and the key switch can register its
  products like the external product (one more cycle per bootstrap).

## 9. All three fixes in Vivado: 100 MHz met at 1, 2 and 4 lanes

The final RTL: key ROM rows registered, the external product's products registered
with an adder tree over the lanes (section 8), and the key switch's products
registered too (its multiply-subtract was the last failing path, 0.14 ns short at 1
lane with DSPs in an intermediate run). Vivado 2020.2, `xc7a100tcsg324-1`, after
routing, `scripts/sweep.sh`, 2026-12-08. Files in `sweep_vivado_pipelined/`.
Bit for bit the same results; cycles per bootstrap `2 + 8·(5 + 128/L) + 67`.

| `EP_LANES` | Cycles | No DSPs: LUTs | Fmax | µs at Fmax | With DSPs: LUTs / DSPs | Fmax | µs at Fmax | µs at 100 MHz |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 1,133 | 10,749 | **107.7 MHz** | 10.52 | 8,804 / 41 | **106.0 MHz** | 10.69 | 11.33 |
| 2 | 621 | 12,919 | **104.5 MHz** | 5.94 | 9,322 / 73 | **101.3 MHz** | 6.13 | 6.21 |
| 4 | 365 | 17,278 | **101.6 MHz** | 3.59 | 9,505 / 139 | **101.5 MHz** | 3.60 | **3.65** |
| 8 | 237 | 26,095 | 75.7 MHz (fails) | 3.13 | 11,679 / 240 (all) | 64.9 MHz (fails) | 3.65 | — |

Before the fixes (section 6), at Fmax:

| `EP_LANES` | No DSPs: Fmax, µs before → after | With DSPs: Fmax, µs before → after |
|---:|---:|---:|
| 1 | 96.6 MHz, 11.64 → 107.7 MHz, 10.52 | 81.4 MHz, 13.82 → 106.0 MHz, 10.69 |
| 2 | 97.1 MHz, 6.30 → 104.5 MHz, 5.94 | 81.5 MHz, 7.51 → 101.3 MHz, 6.13 |
| 4 | 80.4 MHz, 4.43 → 101.6 MHz, 3.59 | 62.0 MHz, 5.74 → 101.5 MHz, 3.60 |
| 8 | 58.7 MHz, 3.89 → 75.7 MHz, 3.13 | 46.2 MHz, 4.94 → 64.9 MHz, 3.65 |

- **Timing met at 100 MHz for 1, 2 and 4 lanes, with and without DSPs**: these six
  bitstreams can run on the board clock. Before, none did.
- **Best on the board: 4 lanes with DSPs**, 3.65 µs per bootstrap at 100 MHz with
  9,505 LUTs (15%) and 139 DSPs. Faster than the old best (3.89 µs, 8 lanes without
  DSPs, which failed timing) at 37% of its LUTs.
- **DSPs are no longer slower.** With the products registered, Vivado uses the DSP48's
  own register, and the DSP builds now reach the same clock as the LUT builds at a
  fraction of the LUTs (4 lanes: 9.5k vs 17.3k).
- **Critical paths now:** at 1, 2 and 4 lanes with DSPs, the worst path is the reset
  fanning out to the accumulators (8.8-9.3 ns, almost all routing, 0 logic levels):
  the datapath is no longer the limit. Without DSPs: the CMux's rotate-and-subtract
  into `diff` (1 lane, 9.1 ns) and the key switch's digit-register load (4 lanes,
  9.6 ns, routing).
- **8 lanes still fail.** Without DSPs: product registers → 8-lane adder tree → `acc`,
  20 logic levels, 13.2 ns. With DSPs: Vivado packed the adder tree into a chain of 6
  DSP48s (15.3 ns), and all 240 DSPs are used. Fix: register the tree's output before
  the accumulator (one more cycle per CMux step), and keep the tree's adds out of the
  DSPs. Even failing, 8 lanes without DSPs is the fastest per bootstrap at its own Fmax
  (3.13 µs at 75.7 MHz, which needs a slower clock from an MMCM).

## What these numbers are not

- The ECP5 Fmax numbers are for a slower, low-cost FPGA family. The only Xilinx
  timing is Vivado's estimate before routing (section 3).
- Nothing from `external_product` up fits on any ECP5, and `bootstrap` doesn't
  fit an Artix-7 200T either, so no module that does a CMux step has been routed.

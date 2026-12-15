# Homomorphic encryption in Python and SystemVerilog: BFV and TFHE bootstrapping

Directed research project. Two fully homomorphic encryption (FHE) schemes are
first written as small Python programs, and those programs are then used as
the **golden model** for a hardware version in SystemVerilog, aimed at an FPGA:

- **BFV** (Brakerski / Fan–Vercauteren): encryption, decryption and
  homomorphic addition in hardware.
- **TFHE programmable bootstrapping**: the full bootstrap in hardware,
  clocked and folded (a few multipliers reused over many cycles),
  synthesized and placed and routed for the Nexys A7's FPGA (not run on the
  board).

**The two schemes are separate, independent designs.** They share the method
(Python first, hardware checked against it bit for bit) but no code, keys or
ciphertexts: a BFV ciphertext cannot go into the TFHE bootstrap. Connecting
them (scheme switching) is not built; see
[Not built yet](fhe-bhv/README.md#not-built-yet).

The parameters are deliberately tiny, so every value can be followed and
checked by hand. **None of this is secure.**

| Scheme | Parameters |
|---|---|
| BFV | N = 4, q = 40961, t = 2 |
| TFHE | n = 8, N = 16, q = 2^16 |

More detail: [`fhe-golden/README.md`](fhe-golden/README.md) (every Python
file) and [`fhe-bhv/README.md`](fhe-bhv/README.md) (every `.sv` file:
ports, math and code; testbenches; synthesis).

---

## How we worked: Python first, then hardware checked against it

```
 1. Python model              2. Test vectors                  3. Hardware                 4. Synthesis
 fhe-golden/,                 fhe-bhv/data/                    fhe-bhv/rtl/, tb/
 fhe-golden/tfhe/             gen_data.py
 keygen, encrypt, decrypt,    gen_tfhe_data.py                 one module at a time;       area and Fmax for
 add, bootstrap ...     ───►  random.seed(SEED)          ───►  each testbench reads   ───► the Nexys A7's FPGA
 integer-only, exact          keys, noise, inputs and          the .hex files and          (keys from the same
                              Python's outputs → *.hex         compares bit for bit        .hex files, in ROM)
```

The Python section below covers steps 1 and 2, and the Verilog section
covers steps 3 and 4.

---

## Python: the golden model

### 1. The Python model

Each scheme was written in Python first, to understand it and to have
something to check the hardware against:

```
fhe-golden/                  BFV
├── params.py                N, q, t, Δ, σ, seed
├── poly.py                  negacyclic polynomial arithmetic in Z_q[x]/(x^N + 1)
├── sampling.py              uniform, binary and Gaussian polynomials
├── scheme.py                keygen, encrypt, decrypt
├── encoding.py              encode, decode
├── operations.py            homomorphic addition and multiplication
├── relin.py                 relinearization
├── noise.py                 noise measurement
├── experiments.py           repeated addition and multiplication until decryption fails
├── bootstrap.py             placeholder only: decrypts and re-encrypts with the secret key
└── tfhe/                    TFHE
    ├── arith.py             gadget decomposition
    ├── lwe.py               LWE ciphertexts, key switching
    ├── glwe.py              GLWE and GGSW ciphertexts, external product, CMux,
    │                        sample extraction
    ├── bootstrap.py         blind rotation, full programmable bootstrap
    │                        (programmable_bootstrap)
    └── test_tfhe.py         tests the TFHE model on its own
```

Python was written so that it can serve as a reference for hardware:

- **Integers only.** Rounding, modulus switching and decomposition use exact
  integer arithmetic. Floats appear only when sampling Gaussian noise, and
  the result is rounded to an integer straight away. So every value the
  hardware computes has one exact expected value.
- **Every hardware module has a Python counterpart**, for example
  `encrypt.sv` ↔ `scheme.encrypt`, `cmux_seq.sv` ↔ `glwe.cmux`,
  `bootstrap_seq.sv` ↔ `bootstrap.programmable_bootstrap`.

Every Python file, with its inputs, outputs and details, is described in
[`fhe-golden/README.md`](fhe-golden/README.md).

### 2. Randomness and seeding

**All randomness stays in Python. The hardware contains no random number
generator and no key generation.** Python makes the keys, the noise and the
inputs, computes the outputs, and writes all of them to `.hex` files. The
hardware gets the same keys, noise and inputs, so its outputs must equal
Python's exactly.

How this is kept reproducible:

- **One fixed seed.** `SEED = 1` in `fhe-golden/params.py` and
  `fhe-golden/tfhe/params.py`. The Python demos call `random.seed(SEED)` before
  anything else, so a run always prints the same numbers.
- **The generators take a seed.** `gen_data.py` and `gen_tfhe_data.py` call
  `random.seed(seed)` once at the start: the default is `SEED`, or a seed
  given on the command line. The same seed always gives byte-identical
  `.hex` files. The files in this repository are the seed-1 files.
- **The draw order is fixed.** Every vector is drawn in a fixed order from
  the one generator: the keys first, then the inputs. The generators write
  only the files the testbenches and the key ROMs read.
- **Each file records its seed** in its first line, for example
  `// c0: N=4 q=40961 seed=1, written by fhe-bhv/data/gen_data.py`.
- **Trying other seeds.** Regenerate the files with another seed and run the
  testbenches again. For example, the BFV repeated-addition testbench fails
  at exactly the level Python predicts on seeds 1, 2, 3, 7, 42 and 123
  (level 891 for seed 1).

```bash
cd fhe-bhv
python data/gen_data.py              # BFV vectors, seed 1  -> data/input/, data/golden/
python data/tfhe/gen_tfhe_data.py    # TFHE vectors, seed 1 -> data/tfhe/input/, golden/
python data/gen_data.py 7            # another seed
```

Toy shortcut: in BFV the encryption noise (`u`, `e1`, `e2`) is an *input* of
the hardware, read from the files, so every encryption with the same files
reuses the same noise. Real hardware would need a sampler.

### 3. Test vectors: the `.hex` files

The `.hex` files are how Python and the hardware share data:

- One value per line, in hex, value 0 first, after a `//` header line.
  Testbenches load them with `$readmemh`, which skips the comment.
- Larger objects are flattened into one list. The comment at the top of each
  generator gives the layout, for example in `bs_in_a.hex` line `c*n + i` is
  mask entry `a[i]` of bootstrap input `c`.
- The files are in two folders, by what they hold. **`input/`**: what the
  hardware reads, the keys, the noise and the inputs to process. **`golden/`**:
  Python's results for those inputs, which the hardware must match (`c0`,
  `c1`, `add_c0`, `bs_out_a`, ...). BFV files are in `fhe-bhv/data/input/`
  and `fhe-bhv/data/golden/`, TFHE files in `fhe-bhv/data/tfhe/input/` and
  `fhe-bhv/data/tfhe/golden/`.
- Testbenches read the files when the simulation starts, so a new seed
  needs no change to the testbenches.

---

## Verilog: the hardware

### 1. The SystemVerilog modules

The hardware was built bottom-up, one module at a time. Each module was
tested against Python before the next one used it:

```
fhe-bhv/
├── rtl/
│   ├── fhe_pkg.sv               BFV parameters, mirror of fhe-golden/params.py
│   ├── modulo/                  (a ± b) mod q on one coefficient
│   ├── poly/                    polynomial add, a * u for a binary u
│   ├── bfv/                     encode, encrypt, decode, decrypt, ct_add
│   ├── top_level.sv             BFV: encrypt two messages and add them
│   ├── tfhe/
│   │   ├── tfhe_pkg.sv          TFHE parameters, mirror of TINY in fhe-golden/tfhe/params.py
│   │   ├── mod_switch.sv        step 1 of the bootstrap: q -> 2N
│   │   ├── blind_rotate_seq.sv  step 2: n CMux steps (cmux_seq.sv, external_product_seq.sv)
│   │   ├── sample_extract.sv    step 3: GLWE -> LWE
│   │   ├── keyswitch_seq.sv     step 4: back to the LWE key s
│   │   ├── bootstrap_seq.sv     the full bootstrap (1133 cycles)
│   │   └── bsk_rom.sv, ksk_rom.sv   the keys, in on-chip ROM
│   └── board/
│       └── nexys_a7_top.sv      top level for synthesis: clocked bootstrap + key ROMs
├── tb/                          self-checking testbenches (bfv/, tfhe/)
├── data/                        the .hex files from Python: input/, golden/ (see above)
├── scripts/                     lint, simulate, synthesize, place and route
└── constraints/nexys_a7.xdc     clock and pins for place and route
```

- **BFV**: encryption, decryption and homomorphic addition. Multiplication
  and relinearization exist only in Python.
- **TFHE**: the four steps of the programmable bootstrap, folded so that a
  few multipliers are reused over many clock cycles (`bootstrap_seq.sv`),
  with the same result as Python bit for bit.
- **Synthesis top level**: `nexys_a7_top` only connects the clocked
  bootstrap to its key ROMs and a 100 MHz clock, for synthesis and place and
  route on the Nexys A7's FPGA (`xc7a100t`). It has no switches or LEDs and
  was not run on the board. After reset it bootstraps a Python input, then
  bootstraps each output again, and its testbench checks every output
  against Python's chain.

### 2. How it connects to the Python model

- **The same parameters.** `fhe_pkg.sv` and `tfhe_pkg.sv` copy the values
  in the Python `params.py` files. They are separate packages because BFV
  uses a prime q (40961) and TFHE a power of two (2^16).
- **Python's data goes in through the `.hex` files.** Testbenches load them
  with `$readmemh` when the simulation starts. The key ROMs load the same
  files when the design is synthesized, so the synthesized design holds
  exactly Python's keys.
- **Every testbench is self-checking.** It prints `PASS <name>`, or `FAIL`
  and an error count, and checks up to three things:
  1. the output equals Python's, bit for bit;
  2. the output decrypts to the expected message (`m`, or `f(m)` after a
     bootstrap), with the noise inside the bound;
  3. for clocked modules, `done` rises exactly at the documented cycle, and a
     reset or an extra `start` in the middle of a run is handled.

### 3. Tools used to run it

| Tool | Used for | Scripts (in `fhe-bhv/scripts/`) |
|---|---|---|
| Verilator 5.036 | lint and simulation of every module and testbench | `lint.sh`, `sim.sh` |
| Git Bash + MSYS2 (UCRT64) | running the scripts on Windows; MSYS2 provides Verilator, g++ and make | all |
| Python 3.13 | writing the `.hex` test vectors | `data/gen_data.py`, `data/tfhe/gen_tfhe_data.py` |
| Vivado 2020.2 | synthesis per module, and place and route of `nexys_a7_top` (area, Fmax) | `synth.sh`, `impl.sh`, `sweep.sh` |
| OSS CAD Suite (Yosys + yosys-slang, nextpnr-ecp5) | open-source synthesis (area on Xilinx 7-series) and place and route (Fmax on a Lattice ECP5) | `synth_yosys.sh`, `pnr_ecp5.sh` |
| Artix-7 `xc7a100tcsg324-1` (the Nexys A7-100T's FPGA) | the part the design is placed and routed for | `impl.sh`, `constraints/nexys_a7.xdc` |

```bash
cd fhe-bhv
bash scripts/lint.sh                    # lint every module
bash scripts/sim.sh tb_bootstrap_seq    # one testbench
bash scripts/sim.sh all                 # every testbench
bash scripts/synth.sh bootstrap_seq     # Vivado synthesis of one module
bash scripts/impl.sh                    # place and route nexys_a7_top
```

The synthesis results are in `fhe-bhv/SYNTHDATA/`. Every module (its ports
and the math behind it), testbench and script is described in
[`fhe-bhv/README.md`](fhe-bhv/README.md).

---

## Quick start

Requirements: Python 3 (standard library only; developed with 3.13) and
Verilator, run from Git Bash on Windows (MSYS2) or any Linux shell. Vivado
is needed only for synthesis and place and route. Details are in
[`fhe-bhv/README.md`](fhe-bhv/README.md).

```bash
# Python models (from the repository root)
(cd fhe-golden && python main.py)                   # BFV experiments: choose 1, 2 or 3
(cd fhe-golden/tfhe && python main.py tiny)         # TFHE bootstrap, every step printed
(cd fhe-golden/tfhe && python test_tfhe.py)         # TFHE tests

# Hardware
cd fhe-bhv
python data/gen_data.py && python data/tfhe/gen_tfhe_data.py   # optional: the files are already in the repo
bash scripts/lint.sh
bash scripts/sim.sh tb_bootstrap_seq             # one testbench
bash scripts/sim.sh all                          # every testbench
```

---

## References

- J. Fan and F. Vercauteren, *Somewhat Practical Fully Homomorphic
  Encryption*, IACR ePrint 2012/144.
- I. Chillotti, N. Gama, M. Georgieva and M. Izabachène, *TFHE: Fast Fully
  Homomorphic Encryption over the Torus*, Journal of Cryptology 33, 2020.
- L. Gong and F. Merchant, *Hardware Acceleration of Fully Homomorphic
  Encryption: A Comprehensive Review of FPGA Implementations*, ACM TRETS
  19(4), 2026. https://doi.org/10.1145/3840385

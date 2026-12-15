# Hardware: BFV and TFHE in SystemVerilog

The hardware half of the project. The two schemes of the Python golden model
in `../fhe-golden/` are written again in SystemVerilog, and every module is
checked against Python bit for bit by a self-checking testbench.

- **BFV** (`rtl/fhe_pkg.sv`, `rtl/modulo/`, `rtl/poly/`, `rtl/bfv/`,
  `rtl/top_level.sv`): encode, encrypt, homomorphic addition, decrypt and
  decode. Combinational, with no multipliers.
- **TFHE programmable bootstrapping** (`rtl/tfhe/`), clocked and folded: 41
  multipliers reused over 1,133 cycles per bootstrap (at `EP_LANES = 1`),
  with the keys in on-chip ROMs. It was synthesized and placed and routed
  for the Nexys A7's Artix-7 (`rtl/board/nexys_a7_top.sv`), not run on the
  board.

**The two are independent designs:** no module, package, key or ciphertext
is shared between them, and a BFV ciphertext cannot go into the TFHE
bootstrap (see [Not built yet](#not-built-yet)).

The parameters are the toy ones of the Python model (BFV: N = 4, q = 40961,
t = 2; TFHE: n = 8, N = 16, q = 2^16, p = 2). **None of this is secure.**

The modules follow the three levels of Gong & Merchant (Table 3):
primitive → scheme → system.

More detail: [`../README.md`](../README.md) (how the Python model, the test
vectors and the hardware fit together),
[`../fhe-golden/README.md`](../fhe-golden/README.md) (the Python functions
each module mirrors) and [`SYNTHDATA/README.md`](SYNTHDATA/README.md) (every
synthesis and place-and-route result).

---

## Running

Requirements: Verilator (developed with 5.036) and bash for simulation, from
Git Bash with MSYS2 UCRT64 on Windows; Python 3 to regenerate the test
vectors. For synthesis, Vivado (2020.2) or the
[OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) (Yosys with
the `yosys-slang` frontend, nextpnr-ecp5), looked for in `$OSS_CAD`, default
`D:/oss-cad-suite`. Run everything from `fhe-bhv/`.

```bash
cd fhe-bhv
python data/gen_data.py                # BFV vectors -> data/input/, data/golden/ (seed = params.SEED)
python data/tfhe/gen_tfhe_data.py      # TFHE vectors -> data/tfhe/input/, data/tfhe/golden/
bash scripts/lint.sh                   # Verilator lint on every module
bash scripts/sim.sh all                # every testbench under tb/
bash scripts/sim.sh tb_bootstrap_seq   # or one testbench, by name
```

Each testbench prints `PASS <name>` or stops with `FAIL` and an error count.
On Windows, `sim.sh` sometimes reports `Permission denied` on a testbench that
just built: the new `.exe` is briefly locked (antivirus). Running it again
works. Synthesis is under
[Synthesis and place and route](#synthesis-and-place-and-route).

```
fhe-bhv/
├── rtl/                  the modules (sections below)
├── tb/                   testbenches: bfv/, tfhe/, tb_top_level.sv
├── data/                 test vectors from Python
│   ├── gen_data.py       BFV vectors
│   ├── input/            BFV: keys, noise, messages (read by the hardware)
│   ├── golden/           BFV: Python's results (the hardware must match them)
│   └── tfhe/
│       ├── gen_tfhe_data.py   TFHE vectors
│       ├── input/        TFHE: keys and bootstrap inputs
│       └── golden/       TFHE: Python's bootstrap outputs
├── constraints/
│   └── nexys_a7.xdc      clock, reset and the two output pins
├── scripts/              lint.sh, sim.sh (Verilator); synth.sh, impl.sh, sweep.sh (Vivado);
│                         synth_yosys.sh, pnr_ecp5.sh (open-source tools)
├── docs/figures/         README figures (.png, drawn from the slides)
├── SYNTHDATA/            synthesis and place-and-route results, per module
└── build/                Verilator and synthesis output, safe to delete
```

## How the code is written

- Polynomials are packed arrays, coefficient 0 at index `[0]`:
  `poly_t = coeff_t [N-1:0]`. All products are negacyclic, in
  `Z_q[X] / (X^N + 1)`, so `X^N = -1`: a term pushed past `X^(N-1)` comes back
  at the bottom with its sign flipped. This rule shows up in almost every
  module.
- Parameters come from a package, `fhe_pkg` (BFV) or `tfhe_pkg` (TFHE),
  never hard-coded, so the same code works for other N and q. Each module
  imports its package in the module header
  (`module x import fhe_pkg::*; (...)`), never at file level.
- No randomness in hardware. Python makes the keys and the noise and writes
  them to `data/`, with the values it computed from them, so every output
  has one exact expected value.
- One module per file, named after the module. Each level only uses the
  levels below it (system → bfv → poly → modulo → pkg). The testbench for
  `rtl/<dir>/<module>.sv` is in `tb/<dir>/`; `lint.sh` and `sim.sh` search
  subfolders, so a new folder needs no script changes.

---

## BFV: `rtl/`

```
rtl/
├── fhe_pkg.sv            parameters and types
├── modulo/
│   ├── mod_add.sv        (a + b) mod q
│   └── mod_sub.sv        (a - b) mod q
├── poly/
│   ├── poly_add.sv       polynomial addition
│   └── poly_mul_bin.sv   a * u for a binary u, no multipliers
├── bfv/
│   ├── encode.sv         m -> Delta * m
│   ├── encrypt.sv        public-key encryption
│   ├── decode.sv         v -> m, two compares
│   ├── decrypt.sv        v = c0 + c1*s, then decode
│   └── ct_add.sv         homomorphic addition
└── top_level.sv          two encryptions and their sum
```

BFV encrypts a message polynomial m (coefficients mod t) as a pair
`(c0, c1)` of polynomials mod q such that

```
c0 + c1*s = Delta*m + v   (mod q),   Delta = floor(q / t),   v small noise
```

and decryption rounds the noise away. Encryption in hardware:

```
pk = (b, a) ───────────────────────────────┐
                                           ▼
message ──► encode ──► Delta*m ──────► encrypt ──► c0, c1
                                           ▲
u, e1, e2 ─────────────────────────────────┘
```

The secret key `s` and the ephemeral `u` are **binary**, so every product in
the BFV half is with a 0/1 polynomial: **no multiplier is built anywhere**,
only modular adders, subtractors and muxes. The whole path is combinational:
no clock, all coefficients in parallel. At N = 4 the chains are short, so
nothing is pipelined; that only pays off at large N, mainly for an NTT.

Encryption is a correctness step, not the research target: on a real system
key generation and encryption run on the client, and the FPGA receives
ciphertexts and keys. Encrypt gives real ciphertexts to test the rest against.

**Status:** `message → encode → encrypt → (c0, c1)` matches Python's
ciphertext exactly, `ct_add` matches Python's sum, and repeated `ct_add` +
`decrypt` fails at exactly the same level as Python (checked on seeds 1, 2,
3, 7, 42, 123).

---

## BFV top level and parameters

### 1. `top_level.sv`

- **In:** the public key `pk_b`, `pk_a`; two messages (`message`,
  `message_2`), each with its own noise (`u`, `e1`, `e2` and `u_2`, `e1_2`,
  `e2_2`).
- **Out:** both ciphertexts (`c0`, `c1` and `c0_2`, `c1_2`) and their sum
  (`add_c0`, `add_c1`).

The BFV system: two encryptions under one public key, then `ct_add`.

```
pk = (b, a), noise u, e1, e2 ───────┐
                                    ▼
message ────► encode ──► encrypt ──► (c0, c1) ─────┐
                                                   ▼
                                                 ct_add ──► (add_c0, add_c1)
                                                   ▲
message_2 ──► encode ──► encrypt ──► (c0_2, c1_2) ─┘
                                    ▲
pk = (b, a), noise u_2, e1_2, e2_2 ─┘
```

Purely combinational. No key generation and no sampler on chip: keys and
noise are ports, driven from Python's files.

Testbench: `tb_top_level`.

### 2. `fhe_pkg.sv`

- **In:** nothing.
- **Out:** the parameters and types every BFV module imports.

The BFV parameters, mirroring `fhe-golden/params.py`.

| Name | Value | Meaning |
|---|---|---|
| `N` | 4 | ring degree: `Z_q[x] / (x^N + 1)` |
| `Q` | 40961 | ciphertext modulus; prime, `Q ≡ 1 (mod 2N)` |
| `T` | 2 | plaintext modulus: one bit per coefficient |
| `DELTA` | `Q / T` = 20480 | message scaling, computed at elaboration (no divider) |
| `COEFF_W` | `$clog2(Q)` = 16 | bits per coefficient |

Types: `coeff_t` is one 16-bit coefficient, `poly_t` is `N` of them.

---

## BFV modules

### 1. `modulo/mod_add.sv`

- **In:** `a`, `b`: coefficients in `[0, q)`.
- **Out:** `out = (a + b) mod q`.

Adds two coefficients and brings the result back into the range 0 to q - 1.
Both inputs are below q, so their sum is below 2q, and subtracting q once
when the sum reaches q is always enough. The sum is kept in 17 bits rather
than 16, because two values just under q = 40961 add up to as much as 81920,
which does not fit in 16 bits. The carry past 16 bits could only be dropped
for free if q were a power of two (as in TFHE); for this prime q the module
costs one 17-bit adder, one comparison with q, one subtractor and a mux.

Python: `% q` in `poly.poly_add`. Tested through `tb_top_level` and `tb_add_until_fail`.

### 2. `modulo/mod_sub.sv`

- **In:** `a`, `b`: coefficients in `[0, q)`.
- **Out:** `out = (a - b) mod q`.

Subtracts one coefficient from another and brings the result back into the
range 0 to q - 1. The difference is computed one bit wider than the inputs;
if the result went negative, that extra top bit (the borrow) is 1, and adding
q once puts it back in range. Unlike addition, no comparison with q is
needed: the borrow bit alone says whether to correct.

Python: `% q`. Tested through `tb_top_level` and `tb_add_until_fail`.

### 3. `poly/poly_add.sv`

- **In:** `a`, `b`: polynomials, coefficients in `[0, q)`.
- **Out:** `out = a + b`, coefficients in `[0, q)`.

Adds two polynomials by adding each pair of matching coefficients with its
own `mod_add`, N of them side by side. Coefficients never affect each other:
nothing carries from one to the next.

Python: `poly.poly_add`. Tested through `tb_top_level`.

### 4. `poly/poly_mul_bin.sv`

- **In:** `a`: a polynomial mod q; `u`: a **binary** polynomial.
- **Out:** `out = a * u` in `Z_q[x] / (x^N + 1)`.

Multiplies a polynomial by a polynomial whose coefficients are all 0 or 1,
without any multipliers. Every product of a coefficient of `a` with a
coefficient of `u` is either that coefficient of `a` or zero, so the whole
product is just a choice of which coefficients of `a` to add up. Each
product term lands at the sum of the two degrees; when that sum reaches N it
wraps around to the bottom with its sign flipped, because `x^N = -1`, so
those terms are subtracted instead of added. For output coefficient `k`,
going over each coefficient `u[j]`:

| case | do |
|---|---|
| `u[j] = 0` | skip |
| `j <= k` | add `a[k - j]` (no wrap) |
| `j > k` | subtract `a[k - j + N]` (wrapped) |

Each output coefficient is a chain of N stages, each a `mod_add` or `mod_sub`
(fixed at build time by `j <= k`) followed by a mux on `u[j]`, so N² = 16
adders/subtractors and no multipliers; it is used for `b*u` and `a*u` in
`encrypt` and `c1*s` in `decrypt`.

Worked example: `a = [1, 2, 3, 4]`, `u = [1, 0, 1, 1]` (`u = 1 + x² + x³`).
Chain `k = 0`:

| stage j | u[j] | term | acc after |
|---|---|---|---|
| 0 | 1 | `+ a[0] = +1` | 1 |
| 1 | 0 | skipped | 1 |
| 2 | 1 | `- a[2] = -3` | `-2` → 40959 (mod_sub adds q back) |
| 3 | 1 | `- a[1] = -2` | 40957 (= -4) |

All four chains give `out = [-4, -5, 0, 7]` mod q. By algebra, with
`x⁴ = -1`, `x⁵ = -x`, `x⁶ = -x²`:

```
a · 1  =  1 + 2x + 3x² + 4x³
a · x² = -3 - 4x +  x² + 2x³
a · x³ = -2 - 3x - 4x² +  x³
sum    = -4 - 5x + 0x² + 7x³
```

Python: `poly.poly_mul`. Tested through `tb_top_level` and `tb_add_until_fail`.

### 5. `bfv/encode.sv`

- **In:** `message`: only bit 0 of each coefficient is used.
- **Out:** `result = Delta * m`.

With t = 2 each coefficient of m is one bit, so `Delta * m` is 0 or Delta:
a mux per coefficient, no multiplier.

```systemverilog
result[i] = message[i][0] ? coeff_t'(DELTA) : '0;
```

An elaboration-time `$error` stops the build if `T != 2`, since the mux
trick only works for one bit per coefficient.

Python: `encoding.encode`. Tested in `tb_top_level` (every plaintext).

### 6. `bfv/encrypt.sv`

- **In:** `message_delta` (`Delta * m`, from `encode`); the public key
  `pk_b`, `pk_a`; the binary ephemeral `u`; the errors `e1`, `e2`, already
  reduced mod q.
- **Out:** the ciphertext `c0`, `c1`.

Encrypts with the public key, and is only wiring between smaller modules.
The first part of the ciphertext, `c0`, is the public key's `b` times `u`,
plus the error `e1`, plus the encoded message. The second part, `c1`, is the
public key's `a` times `u`, plus the error `e2`. The two products use
`poly_mul_bin`, since `u` is binary, and the three additions use
`poly_add`. There is no random sampler on the chip: `u`, `e1` and `e2` come
in as inputs, made by Python and read from `data/` by the testbench. They
arrive already reduced mod q, and the encoded message is below q, so every
input to `poly_add` is in range, as `mod_add` requires.

Python: `scheme.encrypt`. Tested through `tb_top_level`.

### 7. `bfv/decode.sv`

- **In:** `v = c0 + c1*s`, coefficients in `[0, q)`.
- **Out:** `message`: bit 0 of each coefficient, other bits 0.

Decoding removes the noise by rounding: a message bit of 0 puts `v` near 0
(or near q, since small negative noise wraps around), and a bit of 1 puts it
near Delta, half of q. So each coefficient decodes to 1 if it lies in the
middle half of the range, from about a quarter of q to about three quarters
of q, and to 0 otherwise. For q = 40961 that middle band is 10241 to 30720,
with the edges rounded the same way as Python (halves up). In hardware this
is two comparisons against fixed numbers per coefficient, with no division.
It only works for t = 2, and the build stops with an error otherwise.

Python: `encoding.decode`. Tested through `tb_add_until_fail`.

### 8. `bfv/decrypt.sv`

- **In:** the ciphertext `c0`, `c1`; the binary secret key `sk`.
- **Out:** `v = c0 + c1*s`, and `message = decode(v)`.

Decryption: `poly_mul_bin` (`c1*s`, `s` is binary) → `poly_add` → `decode`.
`v` is an output as well, like Python's `decrypt` returns `(message, v)`:
`v - Delta*m` is the noise, and the testbench checks it against Python.

Python: `scheme.decrypt`. Tested through `tb_add_until_fail`.

### 9. `bfv/ct_add.sv`

- **In:** two ciphertexts `(c0, c1)` and `(d0, d1)`, coefficients in `[0, q)`.
- **Out:** `sum0 = c0 + d0`, `sum1 = c1 + d1`.

Adds two ciphertexts without decrypting them, using two `poly_add`: the
first parts are added together, and so are the second parts. Because
decryption only multiplies by the key and adds, decrypting the sum gives the
sum of the two encoded messages plus the sum of their two noises. With t = 2
the messages add mod 2, so each bit of the result is the XOR of the two
message bits. The noises add up too, so every addition makes the ciphertext
noisier, until rounding can no longer remove the noise and decryption fails:
`tb_add_until_fail` keeps adding until that happens, which is at level 891
for seed 1, the same level as Python.

Python: `operations.ciphertext_add`. Tested through `tb_top_level` and
`tb_add_until_fail`.

---

## TFHE building blocks: `rtl/tfhe/`

```
rtl/tfhe/
├── tfhe_pkg.sv                parameters, types, mul_digit
├── mod_switch.sv              q -> 2N
├── monomial_mul.sv            X^e * poly
├── decompose.sv               one coefficient -> signed digits
├── decompose_poly.sv          a polynomial -> digit polynomials
├── poly_add_q.sv              addition mod 2^16
├── poly_sub_q.sv              subtraction mod 2^16
├── sample_extract.sv          GLWE -> LWE
│
├── external_product_seq.sv    GGSW x GLWE, a few digits per cycle
├── cmux_seq.sv                one blind-rotation step
├── blind_rotate_seq.sv        n CMux steps
├── keyswitch_seq.sv           back to the LWE key, one key row per cycle
├── bootstrap_seq.sv           the whole bootstrap
├── bsk_rom.sv                 bootstrapping key ROM
└── ksk_rom.sv                 key switching key ROM
```

TFHE encrypts a message m in `[0, p)` as an **LWE** ciphertext `(a, b)` under
a binary key s of dimension n:

```
b = <a, s> + Delta*m + e   (mod q),   phase = b - <a, s> = Delta*m + e
```

Decrypting rounds the phase to the nearest multiple of Delta. Every
operation on a ciphertext makes e larger, and once it passes Delta/2 the
rounding gives the wrong message. The **programmable bootstrap** fixes this:
it runs the decryption itself under encryption, with the key bits
encrypted, and turns a noisy `LWE(m)` into a fresh `LWE(f(m))`. The rounding
becomes a table lookup in a *test polynomial* v, so any function f of the
message can be applied on the way.

![The bootstrap pipeline and the modules of each step](docs/figures/pipeline.png)

The figures below follow one run of the Python model with the noise turned
off (`python main.py tiny --noiseless` in `fhe-golden/tfhe/`): m = 1,
f = NOT, so the bootstrap should return 0.

The modules in this section are the pieces the bootstrap is built from.
They are combinational. q = 2^16, so reduction mod q is free (drop the high
bits) and negation is two's complement. All vectors come from
`python data/tfhe/gen_tfhe_data.py` (run from `fhe-bhv/`, seed =
`params.SEED`) at the TINY parameters.

### 1. `tfhe_pkg.sv`

- **In:** nothing.
- **Out:** the parameters, types and multiply functions every TFHE module
  imports.

The TFHE parameters, mirroring `TINY` in `fhe-golden/tfhe/params.py`.

| Name | TINY value |
|---|---|
| `Q` (`LOG_Q`) | 2^16 (16) |
| `N` | 16 |
| `K` | 1 |
| `LWE_N` | 8 |
| `P` | 2 |
| `DELTA` | 16384 |
| `BOX`, `H` | 8, 4 |
| `LOG_2N`, `SHIFT` | 5, 11 |
| `PBS_BASE_LOG`, `PBS_LEVEL` | 4, 4 |
| `KS_BASE_LOG`, `KS_LEVEL` | 4, 4 |
| `BIG_N` | 16 |
| `GGSW_ROWS` | 8 |
| `KS_ROWS` | 64 |
| `EP_LANES` | 1 |

- `Q` is a power of two, so reducing mod q is free: the hardware just drops
  the bits above bit 15.
- `DELTA` is q / (2P) rather than q / P, which leaves one spare "padding"
  bit above the message so the bootstrap can tell the messages apart.
- `BOX` is how many coefficients of the test polynomial belong to each
  message value, and `H` is half a box, the offset that keeps small noise
  inside the right box.
- `LOG_2N` and `SHIFT` are the modulus switch: keep the top 5 bits of each
  16-bit value and drop the other 11.
- `PBS_BASE_LOG`/`PBS_LEVEL` and `KS_BASE_LOG`/`KS_LEVEL` say how values are
  split into small signed digits, in the blind rotation and in the key
  switch: 4 digits of 4 bits each, each digit between -8 and 7.
- `BIG_N`, `GGSW_ROWS` and `KS_ROWS` follow from the others: the size of the
  LWE after sample extract, the rows in one bootstrapping-key entry, and the
  rows of the key switching key. In both keys, rows are ordered by which
  value they belong to first and by digit level second, most significant
  digit first.
- `EP_LANES` is how many digits the folded external product handles per
  clock cycle. It can be set from the build command (for example
  `-DEP_LANES=4`) without editing the code.
- `mul_digit` and `mul_ks_digit` multiply a small signed digit by a 16-bit
  coefficient as a 4-bit by 17-bit product instead of a full 16 × 16 one,
  keeping only the low 16 bits; that is all mod 2^16 needs, and it is about
  a quarter of the logic.

### 2. `mod_switch.sv`

- **In:** an LWE ciphertext: mask `a` (8 values) and body `b`, mod q.
- **Out:** `a_ms`, `b_ms`: the same, mod 2N (5 bits each).

Bootstrap step 1: scales every value of the ciphertext down from the range
0 to q - 1 to the range 0 to 2N - 1, so each one can be used as a power of X
in the blind rotation. Since q and 2N are both powers of two, scaling down is
just keeping the top 5 bits of each 16-bit value and rounding with the first
bit that was dropped.

![mod_switch on a_0 = 19550: the top 5 bits plus the rounding bit](docs/figures/mod_switch_bits.png)

In the running example the switched phase comes out as 9 instead of the
ideal m * N/p = 8; the blind rotation absorbs a rounding error this small.

Python: `bootstrap.mod_switch_lwe`. Tested through `tb_bootstrap_seq`.

### 3. `monomial_mul.sv`

- **In:** `poly_in` (mod q) and an exponent `e` in `[0, 2N)`.
- **Out:** `poly_out = X^e * poly_in`.

Multiplies a polynomial by X to the power e, which is a rotation of its
coefficients. Every coefficient moves up by e places (counted mod N); the ones
pushed past the top come back at the bottom with their sign flipped, because
`X^N = -1`. If e is N or more, every coefficient is flipped once more. For
example, with N = 4, multiplying `[1, 2, 3, 4]` by X gives `[-4, 1, 2, 3]`.
The hardware has no multipliers: each output coefficient picks one input
coefficient with a multiplexer and negates it or not. At N = 1024 a
step-by-step barrel shifter would be the smaller way to build it.

![Multiplying by X^3 and X^11 rotates the coefficients; red ones wrapped and were negated](docs/figures/monomial_rotation.png)

This rotation is the key trick of the bootstrap: coefficient 0 of
`X^-t * v` is `v[t]`, so multiplying by a power of X is a table lookup.

Python: `poly.monomial_mul`. Tested through `tb_bootstrap_seq`.

### 4. `decompose.sv`

- **In:** `x`, a value mod q. Parameters `BASE_LOG`, `LEVELS` (default the
  PBS values, 4 and 4).
- **Out:** `digits`: `LEVELS` signed digits in `[-B/2, B/2)`, `digits[0]`
  most significant.

Splits one 16-bit value into four small signed digits, each between -8 and 7,
with weights 4096, 256, 16 and 1, so that the weighted sum of the digits
gives the value back. The external product multiplies each digit by a row of
the key, so its noise grows with the size of a digit (at most 8) instead of
the size of q; allowing negative digits keeps them half as big as plain
digits from 0 to 15. The value is cut into 4-bit pieces from the bottom up:
a piece of 8 or more becomes that piece minus 16, and 1 is carried into the
next piece up; a carry out of the top piece is a multiple of q and is
dropped. The module can also round away low bits first when the digits do
not cover all 16 bits; at TINY they do, so nothing is rounded. It is a short
chain of small adds and compares with no multipliers, and the key switch
reuses it with its own base.

![decompose on x = 248: 4-bit chunks from the bottom, each 8 or more becomes negative and carries 1](docs/figures/decompose_digits.png)

Python: `arith.decompose`. Tested through `tb_bootstrap_seq`, which never
uses the rounding (at TINY the digits cover all 16 bits), so the rounding
path is not tested.

### 5. `decompose_poly.sv`

- **In:** `poly_in`, coefficients mod q.
- **Out:** `digit_polys[l][j]`: digit l of coefficient j.

Splits every coefficient of a polynomial with its own `decompose` (N of them)
and regroups the digits by level: digit polynomial 0 holds the top digit of
every coefficient, digit polynomial 1 the next, and so on. Adding the digit
polynomials back with their weights gives the original polynomial. These
digit polynomials are what the external product multiplies by the key.

Python: `glwe.decompose_poly`. Tested through `tb_bootstrap_seq`.

### 6. `poly_add_q.sv` and `poly_sub_q.sv`

- **In:** two polynomials `x`, `y`, mod q.
- **Out:** `sum = x + y` / `diff = x - y`, mod q.

Add or subtract two polynomials coefficient by coefficient, mod 2^16. A plain
16-bit adder already does the reduction: the carry or borrow out of the top
bit is simply lost, which is the same as adding or subtracting q. So unlike
BFV's `poly_add`, there is no comparison and no correction.

Python: `poly.poly_add`, `poly.poly_sub`. Tested through `tb_bootstrap_seq`.

### 7. `sample_extract.sv`

- **In:** a GLWE ciphertext `(A, B)` (K = 1).
- **Out:** an LWE ciphertext: mask `a` (dimension `BIG_N = 16`) and body `b`.

Bootstrap step 3: after the blind rotation, the wanted result sits in
coefficient 0 of the accumulator's message, and this turns that one
coefficient into an ordinary LWE ciphertext. The body is coefficient 0 of B.
The mask is coefficient 0 of A followed by the other coefficients of A in
reverse order, each negated; the negation comes from terms that wrap past
`X^N = -1` when A is multiplied by the key. It is only wiring and
negation, and adds no noise. The result is under a different key (the 16
coefficients of the GLWE key), not the 8-bit key the bootstrap started from,
so the key switch must follow.

![Sample extract for N = 4: coefficient 0 stays, the rest are reversed and negated](docs/figures/sample_extract.png)

Python: `glwe.sample_extract`. Tested through `tb_bootstrap_seq`.

---

## TFHE bootstrap: `rtl/tfhe/`

The bootstrap is clocked and folded: a few multipliers are reused over many
cycles, and the keys are read one row at a time from ROMs. Every module
gives the same bits as Python.

```
bootstrap_seq
├─ mod_switch
├─ blind_rotate_seq ── cmux_seq ── external_product_seq      ← bsk_rom
├─ sample_extract
└─ keyswitch_seq                                              ← ksk_rom
```

| `EP_LANES` | Multipliers (external product + key switch) | Cycles per external product | Cycles per bootstrap |
|---:|---:|---:|---:|
| 1 | 32 + 9 = 41 | 131 | 1,133 |
| 2 | 64 + 9 = 73 | 67 | 621 |
| 4 | 128 + 9 = 137 | 35 | 365 |
| 8 | 256 + 9 = 265 | 19 | 237 |
| 16 | 512 + 9 = 521 | 11 | 173 |

Cycles per bootstrap = `2 + n * (5 + 8N / EP_LANES)` for the blind rotation,
plus `KS_ROWS + 3` for the key switch, counting the edge that samples
`start` as edge 1. `EP_LANES` is 1 unless the build sets it
(`-DEP_LANES=4` in Verilator, `EP_LANES=4 bash scripts/impl.sh` in Vivado).

All clocked modules share the same handshake: `rst` is synchronous and
active high, and `start` is a one-cycle pulse that is ignored while the
module is busy.

### 1. `external_product_seq.sv` (clocked)

- **In:** `clk`, `rst`, `start`; a GLWE ciphertext `(A, B)` of M; `row`: the
  GGSW row asked for, from the key memory.
- **Out:** `(A_out, B_out)`: a GLWE ciphertext of `mu * M`; `done`;
  `row_idx`: the GGSW row the key memory should show.

Multiplies an encrypted bit mu (one GGSW of the bootstrapping key) by an
encrypted polynomial M, without the key. A and B are split into digits, and
each digit polynomial is multiplied by its GGSW row and summed:

```
D_0..D_3 = digits of A,  D_4..D_7 = digits of B          (decompose_poly, digits in [-8, 8))
A_out = sum_r D_r * row_r.A,   B_out = sum_r D_r * row_r.B
```

The rows hold `mu * 4096, mu * 256, mu * 16, mu * 1`, so the digits come back
together as `mu * M`, and the noise added is the rows' noise times digits of
at most 8: it does not depend on M's own noise. Folding: each cycle
multiplies `EP_LANES` digits by a whole polynomial (`N` multipliers per
lane, for A and B), then rotates that polynomial by `EP_LANES` places.
Done after `3 + 8N / EP_LANES` edges (131 at one lane).

- **`EP_LANES` must divide N** (1, 2, 4, 8 or 16); anything else stops
  elaboration with `$error`. At 16 lanes a whole GGSW row takes one cycle.
- **8 lanes miss 100 MHz** on the Artix-7: the adder tree over the lanes
  plus the accumulator is too long for one cycle (see Synthesis; 16 lanes
  was not built).
- **The rows are read one ahead.** `row_idx` is a register: while row r is
  used it already shows row r + 1, so the key memory must answer
  combinationally, in the same cycle. A clocked (BRAM) key memory would
  need one more cycle per row.
- **A and B only need to be valid on the start edge**: all 128 digits are
  registered then. `A_out`, `B_out` and `done` hold until the next start.
- **A coefficient that wraps past X^N is subtracted**, not added (`X^N = -1`).
  Mixing that up is the classic bug.

Python: `glwe.external_product`. Tested through `tb_bootstrap_seq`.

### 2. `cmux_seq.sv` (clocked)

- **In:** `clk`, `rst`, `start`; the accumulator `(A, B)`; the shift
  `e = a~_i`; `row`: a row of GGSW(s_i).
- **Out:** `(A_out, B_out)`: the accumulator after this step; `done` (a
  one-cycle pulse); `row_idx`.

One blind-rotation step: multiplies the accumulator by `X^e` if the
encrypted key bit `s_i` is 1, and leaves it alone if it is 0, without
learning `s_i`.

```
out = ACC + GGSW(s_i) ⊡ (X^e * ACC - ACC)
```

`X^e * ACC - ACC` is registered on the start edge, the external product runs
on it, and `ACC + prod` is combinational. Done after 132 edges at one lane.

- **`e = 0` is a no-op, bit for bit:** the difference is 0, so the product is
  0 and `out = ACC` whatever the key holds. Python skips these steps; the
  hardware runs them anyway, so the run time never depends on the data.
- **`done` is a one-cycle pulse**, unlike the other modules, which hold
  `done`. `A_out`, `B_out` stay valid after it only while A, B and e do not
  change, since the final addition is combinational.
- **A, B and e must stay stable from start until done.** `blind_rotate_seq`
  keeps them in registers.
- **start is taken only in IDLE**, not while a previous result is shown.

Python: `glwe.cmux`. Tested through `tb_bootstrap_seq`.

### 3. `blind_rotate_seq.sv` (clocked)

- **In:** `clk`, `rst`, `start`; the mod-switched input `a_ms`, `b_ms`; the
  test polynomial `v`; `bsk_row`: the key row asked for.
- **Out:** the accumulator `A_out`, `B_out`; `done`; `bsk_idx`.

Bootstrap step 2: rotates the test polynomial v by the encrypted phase, so
that coefficient 0 of the result is `Delta * f(m)`.

```
init:    ACC = (0, X^-(b~ + H) * v)            no mask: a trivial encryption
step i:  ACC = CMux(ACC, a~_i, bsk[i])         multiplies by X^(a~_i * s_i)
result:  ACC = GLWE( X^-(phase~ + H) * v )
```

The test polynomial is the lookup table: each message owns a box of
N/p = 8 coefficients filled with `Delta * f(m)`; for f = NOT,
v = [Delta × 8, 0 × 8]. Coefficient 0 of `X^-k * v` is `v[k]`, so the
rotation looks up index `phase~ + H`, where H = 4 is half a box. In the
running example `phase~ = 9` and `9 + 4 = 13` lands in box 1, where v holds
0 = NOT(1). The start, `X^-(b~ + H) * v = X^11 * v`, is public, and each
step with `s_i = 1` rotates by `a~_i` more:

![The accumulator, decrypted, after each step that rotates it](docs/figures/acc_rotation.png)

The last row is `X^19 * v = X^-13 * v`, and its coefficient 0 is v[13] = 0.
The hardware never sees these rows: ACC stays encrypted, and every step does
the same work whatever `s_i` is. States IDLE → INIT → (GO → WAIT) × n → DONE;
done after `2 + n * (5 + 8N / EP_LANES) = 1066` edges at one lane.

- **Rounding errors up to ±H still land in the right box.** That is the
  noise budget of the whole bootstrap: the mod-switch rounding plus the
  input's noise, scaled to 2N, must stay below H = 4, which is Delta/2 =
  8192 scaled to 2N. `tb_bootstrap_seq` adds up to ±4000 of the 8192 allowed and still
  decrypts correctly.
- **The padding bit.** Rotating by N or more flips the sign of the lookup,
  because `X^16 = -1`:

  ![X^-5 v reads +Delta from box 0, but X^-21 v reads -Delta](docs/figures/padding_bit.png)

  So `phase~ + H` must stay below N, which is why messages use only the
  lower half of the values mod q (Delta = q / 2p): the top bit of the phase
  is 0. A message or noise that sets it gives `-f(m)` instead of `f(m)`.
- **`-(b~ + H)` is computed in 5 bits**, so the mod 2N wraps by itself.
- **`a_ms` must stay stable until done** (step i reads `a_ms[i]` when it
  starts); `bootstrap_seq` holds it in a register. `v` is read only in INIT.
- **Key address:** `bsk_idx = step * 8 + r`: the step picks the GGSW, the
  external product picks the row.

Python: `bootstrap.blind_rotate`. Tested through `tb_bootstrap_seq`.

### 4. `keyswitch_seq.sv` (clocked)

- **In:** `clk`, `rst`, `start`; an LWE ciphertext under the extracted key
  (`a_in`, dimension 16, and `b_in`); `ksk_row`: the key row asked for.
- **Out:** `a_out` (dimension 8), `b_out`: the same message under the
  original key s; `done`; `ksk_idx`.

Bootstrap step 4: moves the ciphertext from the 16-coefficient key that
sample extract leaves it under back to the 8-bit key s, so the output can
be bootstrapped again. Each mask entry is split into 4 digits, and each
digit times its key row is subtracted, one key row per cycle with 9
multipliers:

```
out = (0, b_in) - sum_{j,l} d_{j,l} * ksk[j*KS_LEVEL + l]
```

Row `j*KS_LEVEL + l` encrypts `S_j * g_l` under s, so the sum encrypts
`<a_in, S>` and the phase carries over, plus the key's noise times small
digits. Done after `KS_ROWS + 2 = 66` edges.

- **`KS_BASE_LOG * KS_LEVEL` must be at most `LOG_Q`**, else `$error`. At
  TINY it is exactly 16, so the digits cover every bit and nothing is
  rounded away; with fewer digits the dropped low bits would add noise.
- **The ROM read and the multiply each get a cycle.** The row is registered
  first (`row_r`), and `ksk_idx` returns to 0 when a run ends, so row 0 is
  already waiting for the next start: back-to-back runs need no extra cycle.
- **a_in, b_in only need to be valid on the start edge.**
- **The products are subtracted one cycle after the multiply**, so the last
  row needs an extra DRAIN cycle.

Python: `lwe.keyswitch`. Tested through `tb_bootstrap_seq`.

### 5. `bootstrap_seq.sv` (clocked)

- **In:** `clk`, `rst`, `start`; an LWE ciphertext `a_in`, `b_in`; the test
  polynomial `v`; `bsk_row`, `ksk_row`: the key rows asked for.
- **Out:** `a_out`, `b_out`: `LWE(f(m))`; `busy`; `done`; `bsk_idx`,
  `ksk_idx`.

The whole bootstrap: `LWE(m)` in, a fresh `LWE(f(m))` under the same key
out, with f chosen by v. States IDLE → BR → KS → DONE, 1,133 edges at one
lane (621 / 365 / 237 / 173 at 2 / 4 / 8 / 16).

```
1. mod_switch       (a, b) mod q -> (a~, b~) mod 2N          registered at start
2. blind_rotate     ACC = X^-(phase~ + H) * v                n = 8 CMux steps
3. sample_extract   coefficient 0 of ACC as LWE under S      wiring
4. keyswitch        back to s, dimension LWE_N
```

- **The input is registered on the start edge**, so `a_in`, `b_in` may
  change right after; `tb_bootstrap_seq` scrambles them mid-run to check.
- **start is ignored while `busy`** (BR or KS) and taken again in DONE, so
  runs can follow each other directly. `a_out`, `b_out` and `done` hold
  until the next start.
- **A reset mid-run** returns every state machine to IDLE and clears done;
  the next run is correct (checked in `tb_bootstrap_seq`).
- **The keys are outside the module.** It drives `bsk_idx`, `ksk_idx` and
  expects `bsk_row`, `ksk_row` in the same cycle, so the key memories must
  be combinational (`bsk_rom`, `ksk_rom`).
- **The output can be bootstrapped again.** It is under the same key and
  has fresh noise: `tb_bootstrap_seq` chains bootstraps on the hardware's
  own output and every link still matches Python.

Python: `bootstrap.programmable_bootstrap`. Testbench: `tb_bootstrap_seq`.

### 6. `bsk_rom.sv` and `ksk_rom.sv`

- **In:** `idx`: a row number. Parameter `DATA_DIR`: where the `.hex` files
  are.
- **Out:** `row`: that row of the key, combinationally.

The two keys as ROMs, filled by `$readmemh` when the design is built, so the
keys are part of the FPGA image. `bsk_rom` holds 64 GLWE rows of 512 bits
(row `i*8 + r` is row r of `bsk[i]`, 32,768 bits); `ksk_rom` holds 64 LWE
rows of 144 bits (row `j*KS_LEVEL + l`, 9,216 bits).

- **Read without a clock**, so on a Xilinx FPGA they become distributed ROM
  in LUTs (about one LUT6 per output bit), not block RAM, which reads on a
  clock edge. That is what the one-row-ahead reads above rely on.
- **`DATA_DIR` is relative to where the tool runs**: `fhe-bhv/` for
  `sim.sh`; `impl.sh` passes an absolute path.
- **The `.hex` files start with a comment line.** Verilator accepts it;
  `impl.sh` copies the files to `build/impl/mem/` without it for Vivado.
- **Changing the keys means rebuilding** the FPGA image (rerun
  `gen_tfhe_data.py`, then synthesis).

Python: `Keys(TINY).bsk`, `.ksk` (written by `gen_tfhe_data.py`). Tested
through `tb_bootstrap_seq`.

---

## Synthesis top level: `rtl/board/`

### 1. `nexys_a7_top.sv` (clocked)

- **In:** `CLK100MHZ` (the 100 MHz oscillator), `CPU_RESETN` (reset, active
  low). Parameter `DATA_DIR`.
- **Out:** `done` (one cycle when a bootstrap has finished), `result` (XOR of
  all output bits).

The folded bootstrap with its key ROMs, connected and clocked, for synthesis
and place and route on the Nexys A7's Artix-7 (XC7A100T). There is no user
interface (no switches, buttons or LEDs): the design is built to measure
area and Fmax, not run on a board.

```
CPU_RESETN ─► 2-FF sync ─► rst ──┐
                                 ▼
bs_ch_in_*.hex ───────┐   ┌─ bootstrap_seq ─┬─► a_out, b_out ─► XOR ─► result
                      └─► │  f = identity   │        │
     previous output ────►│                 ├─► done │
          ▲               └─┬───────────┬───┘        │
          └─────────────────│───────────│────────────┘
                         bsk_rom     ksk_rom
```

- **Bootstraps back to back after reset**, without a start input
  (`start = !rst && !busy`): the first on Python's chain input (`bs_ch_in_*.hex`,
  a noisy encryption of m = 1), each next one on the previous output. So the
  bootstrap's input is a register, not a constant synthesis could fold away.
- **`result` depends on the whole output**, so synthesis keeps all of the
  logic, with one output pin.
- **Reset** is synchronized with two flip-flops; the test polynomial is the
  identity, from `bs_v.hex`.
- **Pins** (`constraints/nexys_a7.xdc`): clock E3 (10 ns), reset C12, `done`
  and `result` on Pmod JA pins 1 and 2 (C17, D18). The reset input and the
  two outputs are false paths, so timing is register to register.
- **Timing:** `done` every 1,133 cycles at `EP_LANES = 1`: the edge that ends
  the DONE cycle starts the next bootstrap.

Tested in part 4 of `tb_bootstrap_seq`, which checks each output against
the next link of Python's chain.

---

## Testbenches

Self-checking: each prints `PASS <name>` or stops with `FAIL` and an error
count. Where a row names a mistake, putting that mistake into the module
makes the testbench fail.

| File | Tests |
|---|---|
| `tb/bfv/tb_add_until_fail.sv` | The repeated-addition experiment from `fhe-golden/experiments.py`, in hardware: keeps adding `(c0, c1)` to a running sum with `ct_add`, decrypts every level with `decrypt`, prints the noise per coefficient, and stops at the first level that decrypts wrong. It must fail at the same level as Python (`data/golden/add_fail_level.hex`): 891 for seed 1, and 410 to 2926 on the other seeds above. |
| `tb/tb_top_level.sv` | Reads both messages, `pk_b`, `pk_a` and both sets of noise from `data/input/`, drives `top_level`, and compares all three ciphertexts with Python's `data/golden/c0.hex`, `c1`, `c0_2`, `c1_2`, `add_c0`, `add_c1`. Then `encode` on its own: all-zeros, all-ones and every plaintext polynomial, against `Delta * m`. |
| `tb/tfhe/tb_bootstrap_seq.sv` | The whole programmable bootstrap, with the keys in `bsk_rom` and `ksk_rom`. Python bootstraps 10 fresh LWE encryptions under `lwe_s` with the TINY keys: `m = 0, 1` with `f` = identity and NOT, four with ±3000 and two with ±4000 extra noise on `b` (`Delta/2 = 8192`). Each run pulses `start`: `done` comes after 1133 edges (at `EP_LANES = 1`; 621 / 365 / 237 / 173 at 2 / 4 / 8 / 16, all passing) with `busy` set in between, and the output LWE equals `programmable_bootstrap` bit for bit and decrypts under `lwe_s` to `f(m)`. One run scrambles `a_in`, `b_in` right after the start edge and pulses `start` again mid-run (both ignored). A chain: a noisy (`+4000`) `m = 1` bootstrapped 4 times, each from the hardware's own previous output, equals Python's chain link by link and stays `m = 1`. A reset mid-run clears `done` and the output; the next run is correct. Last, the synthesis top level `nexys_a7_top` (held in reset until then) runs on its own: for each of Python's 4 chain links the output equals the link bit for bit, `result` is the XOR of that output, and `done` comes 1133 cycles after the first start and after each previous `done`, for one cycle; a reset mid-run starts the chain again. |

The BFV building blocks have no testbenches of their own. `encode`,
`encrypt`, `poly_mul_bin`, `poly_add`, `mod_add`, `mod_sub` and `ct_add` are
covered through `tb_top_level`, and `decode`, `decrypt`, `poly_mul_bin` and
`ct_add` through `tb_add_until_fail`. Likewise every TFHE module is covered
through `tb_bootstrap_seq`, which runs all of them on every bootstrap and
checks the output bit for bit. The one path no testbench reaches is the
rounding in `decompose`, which TINY does not use.

---

## Test vectors: `data/`

```bash
python data/gen_data.py                # BFV, seed = params.SEED
python data/gen_data.py 7              # a given seed
python data/tfhe/gen_tfhe_data.py      # TFHE, seed = params.SEED
```

Both generators import the Python model from `../fhe-golden/`, seed it, and
write one value per line in hex, with a `//` header line that records the
seed. Each writes two folders: `input/` for what the hardware reads (keys,
noise, inputs) and `golden/` for Python's results, which the hardware must
match. Testbenches and ROMs read them with `$readmemh` when the simulation
starts, so new vectors need no rebuild.

- **BFV.** `data/input/`: the public key `pk_b`, `pk_a`, the secret key `sk`,
  and for each of two encryptions its noise (`u`, `e1`, `e2`; `u_2`, `e1_2`,
  `e2_2`) and message (`message`, `message_2`), coefficient 0 first.
  `data/golden/`: the two ciphertexts (`c0`, `c1`; `c0_2`, `c1_2`), their
  sum (`add_c0`, `add_c1`), and `add_fail_level`, the level where Python's
  repeated-addition experiment first decrypts wrong. The second case is drawn after the first, so the
  first case's files do not change for a given seed.
- **TFHE.** `data/tfhe/input/`: the LWE key `lwe_s`, the two keys read by
  the ROMs (`br_bsk_*`, `ks_ksk_*`), the test polynomials `bs_v`, the ten
  bootstrap inputs (`bs_in_*`, with their `bs_m`, `bs_f`), and the chain's
  input `bs_ch_in_*` that `nexys_a7_top` also starts from.
  `data/tfhe/golden/`: Python's bootstrap outputs (`bs_out_*`, `bs_fm`)
  and the chain's four links (`bs_ch_out_*`).
  Each generator's header comment lists every file and its line layout.

Toy only: the noise is fixed in the files, so every encryption with the same
files reuses the same `u`, `e1`, `e2`.

---

## Synthesis and place and route

Vivado (`scripts/synth.sh`, `impl.sh`, `sweep.sh`) and the open-source tools
(`synth_yosys.sh`, `pnr_ecp5.sh`); each script lists its options at the top.
Every result with its reports is in [`SYNTHDATA/README.md`](SYNTHDATA/README.md).

**The building blocks on ECP5** (routed):

| Module | ECP5 LUT4 | Fmax after routing |
|---|---:|---:|
| `mod_switch` | 90 | 374.5 MHz |
| `decompose_poly` | 416 | 128.0 MHz |
| `monomial_mul` | 2,257 | 101.6 MHz |
| `poly_add_q` / `poly_sub_q` | 320 | ~321 MHz |
| `sample_extract` | 300 | 322.5 MHz |

**The bootstrap on the Nexys A7-100T** (Vivado 2020.2, `xc7a100tcsg324-1`,
10 ns clock, after routing, `nexys_a7_top`; SYNTHDATA section 9):

| `EP_LANES` | Cycles | No DSPs: LUTs, Fmax | With DSPs: LUTs / DSPs, Fmax | Bootstrap at 100 MHz |
|---:|---:|---:|---:|---:|
| 1 | 1,133 | 10,749, 107.7 MHz | 8,804 / 41, 106.0 MHz | 11.3 µs |
| 2 | 621 | 12,919, 104.5 MHz | 9,322 / 73, 101.3 MHz | 6.2 µs |
| 4 | 365 | 17,278, 101.6 MHz | 9,505 / 139, 101.5 MHz | **3.65 µs** |
| 8 | 237 | 26,095, 75.7 MHz (fails) | 11,679 / 240, 64.9 MHz (fails) | — |

- **100 MHz is met at 1, 2 and 4 lanes, with and without DSPs.** Best: 4
  lanes with DSPs, 3.65 µs per bootstrap with 9,505 LUTs, about 15% of the
  chip (63,400 LUTs, 240 DSP48s). 8 lanes fail: the 8-lane adder tree plus
  the accumulator is too long for one clock (13.2 ns without DSPs; with DSPs
  Vivado chains the adds through 6 DSP48s).
- **These numbers were measured with the earlier board wrapper** (switches,
  LEDs and 10 test cases in ROM). The current `nexys_a7_top` keeps the same
  bootstrap and key ROMs without that interface; Yosys on it gives 41
  DSP48E1, 3,092 registers and 740 CARRY4, the same bootstrap logic.

---

## Not built yet

BFV multiplication is the next step for the BFV hardware. It needs a real
reduction mod q and a modular multiplier (the first real BFV multipliers),
then a general negacyclic polynomial multiply built from them. A ciphertext
multiplication first centers its inputs into (-q/2, q/2], since that cuts the
noise growth a lot: in Python, over 200 seeds, ciphertexts survive about
11.7 multiplications in a row with centering and 4.8 without. It then takes the tensor product without reducing mod q,
scales the result by t/q with rounding, and relinearizes it from three
polynomials back to two with the relinearization keys, which needs the
polynomials split into digits (bit slicing only). Later, the number-theoretic
transform (NTT) would replace the schoolbook multiplication; q = 40961
already allows it for N up to 4096. A controller and on-chip memory for the
ciphertexts and keys would turn the modules into a system. Each of these
has its Python counterpart already (`poly.poly_mul`, `poly.center_poly`,
`operations.ciphertext_mul`, `relin.relinearize`).

**Connecting BFV to TFHE** (scheme switching), so that a BFV result can be
bootstrapped with a function f, would need:

1. **Extract:** one coefficient of a BFV ciphertext `(c0, c1)` as an LWE
   ciphertext of dimension 4 under the BFV key (wiring and negation mod
   40961, as in `sample_extract.sv`).
2. **Modulus switch from a prime:** `round(x * 2N / 40961)` needs a constant
   multiply and shift, not just bit slicing as for q = 2^16.
3. **A bootstrapping key for the BFV key:** made in Python, with the 4 key
   bits padded by zeros to n = 8, so the TFHE hardware stays as it is.
4. **The encoding:** BFV puts m = 1 at q/2 with no padding bit, so q/4 is
   added to b first and the test polynomial reads the sign, as in the
   original TFHE gate bootstrapping.

The other way, TFHE back to BFV, needs a packing key switch (several LWE
ciphertexts into one polynomial ciphertext) and is much more work.

`relin_keygen` stays in Python. For TFHE, the REAL parameters (n = 630,
N = 1024, q = 2^32) would need the external product folded much further or
an NTT/FFT.

---

## References

- J. Fan and F. Vercauteren, *Somewhat Practical Fully Homomorphic
  Encryption*, IACR ePrint 2012/144.
- I. Chillotti, N. Gama, M. Georgieva and M. Izabachène, *TFHE: Fast Fully
  Homomorphic Encryption over the Torus*, Journal of Cryptology 33, 2020.
- L. Gong and F. Merchant, *Hardware Acceleration of Fully Homomorphic
  Encryption: A Comprehensive Review of FPGA Implementations*, ACM TRETS
  19(4), 2026. https://doi.org/10.1145/3840385

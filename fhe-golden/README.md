# Python golden model: BFV and TFHE

The Python half of the project. Two fully homomorphic encryption (FHE)
schemes are written as small, readable Python programs, and those programs
are the **golden model** for the SystemVerilog hardware in `../fhe-bhv/`:
the hardware is checked against these functions bit for bit.

- **BFV** (`fhe-golden/`): key generation, encryption, decryption, addition,
  multiplication with relinearization, and noise experiments.
- **TFHE programmable bootstrapping** (`fhe-golden/tfhe/`): LWE, GLWE and
  GGSW ciphertexts, external product, CMux, blind rotation, sample
  extraction and key switching, put together into the full bootstrap.

The parameters are deliberately tiny, so every value can be followed and
checked by hand. **None of this is secure.**

| Scheme | Parameters |
|---|---|
| BFV | N = 4, q = 40961, t = 2 |
| TFHE | n = 8, N = 16, q = 2^16 |

More detail: [`../README.md`](../README.md) (how the Python model, the test
vectors and the hardware fit together) and
[`../fhe-bhv/README.md`](../fhe-bhv/README.md) (the hardware).

---

## Running

Requirements: Python 3, standard library only (developed with 3.13). Run
each program from its own folder: the files import each other by name, and
`tfhe/` has files with the same names as the BFV folder (`params.py`,
`poly.py`, `sampling.py`, `bootstrap.py`).

```bash
cd fhe-golden
python main.py                     # BFV: asks for experiment 1, 2 or 3

cd tfhe
python main.py tiny --noiseless    # TFHE, n = 8, N = 16, no noise: every value exact
python main.py tiny                # same, with noise
python main.py real                # n = 630, N = 1024: timing, noise, a gate circuit
python test_tfhe.py                # TFHE tests on the tiny parameters (seconds)
python test_tfhe.py --real         # also the real parameters (a few minutes)
```

## How the code is written

- **A polynomial is a Python list** of N integers in `[0, q)`, coefficient 0
  first. All products are negacyclic, in `Z_q[x] / (x^N + 1)`, so
  `x^N = -1`.
- **Integers only.** Rounding uses `round_div` (integer, halves up), never
  floats. Floats appear only inside the Gaussian sampler, whose result is
  rounded straight away, so every value has one exact expected value for the
  hardware.
- **One seed.** `SEED = 1` in both `params.py` files. `main.py` and
  `test_tfhe.py` call `random.seed(SEED)` first, so every run prints the
  same numbers. The test-vector generators in `../fhe-bhv/data/` seed the
  same way (see the root README).
- **Each file below starts with its inputs and outputs** and a one-line
  summary, then a table of its functions and the details that matter.

---

## BFV: `fhe-golden/`

```
fhe-golden/
├── params.py         parameters
├── poly.py           polynomial arithmetic
├── sampling.py       random polynomials
├── encoding.py       message <-> polynomial mod q
├── scheme.py         keygen, encrypt, decrypt
├── operations.py     homomorphic addition and multiplication
├── relin.py          relinearization
├── noise.py          noise measurement
├── experiments.py    the three experiments
├── bootstrap.py      toy bootstrap (placeholder)
└── main.py           entry point
```

Each file only uses the ones above it: `params` ← `poly`, `sampling` ←
`encoding` ← `scheme` ← `relin` ← `operations` ← `experiments` ← `main`.

### 1. `params.py`

- **In:** nothing.
- **Out:** the constants every other file imports.

The BFV parameter set, kept tiny so values can be checked by hand.

| Name | Value | Meaning |
|---|---|---|
| `N` | 4 | ring degree: polynomials have 4 coefficients |
| `q` | 40961 | ciphertext modulus; prime, and `q ≡ 1 (mod 2N)` for N ≤ 4096, so an NTT is possible later |
| `t` | 2 | plaintext modulus: message coefficients are bits |
| `Delta` | `q // t` = 20480 | scaling factor between message and ciphertext |
| `BASE` | 8 | digit base for relinearization |
| `SIGMA` | 3.2 | width of the Gaussian error |
| `SEED` | 1 | random seed |

Mirrored in hardware by `fhe-bhv/rtl/fhe_pkg.sv`.

### 2. `poly.py`

- **In:** polynomials (lists of N integers) and a modulus.
- **Out:** polynomials, or integers.

Polynomial arithmetic in `Z_q[x] / (x^N + 1)`, plus the integer helpers the
scheme needs.

| Function | In | Out |
|---|---|---|
| `poly_add(a, b, modulus)` | two polynomials, modulus | `(a_i + b_i) mod modulus` |
| `poly_mul(a, b, modulus)` | two polynomials, modulus | negacyclic product, reduced mod modulus |
| `poly_mul_raw(a, b)` | two polynomials | negacyclic product, **not** reduced |
| `centered_mod(x, modulus)` | integer, modulus | the representative in `(-modulus/2, modulus/2]` |
| `center_poly(poly)` | polynomial mod q | every coefficient centered mod q |
| `round_div(a, b)` | integers, `b > 0` | `round(a / b)`, halves up, no floats |

- **`poly_mul` is schoolbook.** A term `a_i b_j` of degree `i + j ≥ N` wraps
  to degree `i + j - N` with a minus sign.
- **`poly_mul_raw` is for multiplication.** The product must be scaled by
  `t/q` *before* it is reduced mod q (see `operations.py`).
- **`round_div(a, b) = floor((2a + b) / 2b)`.** It rounds halves up like the
  hardware does, and works for negative `a` because `//` floors.

### 3. `sampling.py`

- **In:** nothing (uses `random`).
- **Out:** one polynomial of N coefficients.

The three kinds of random polynomial BFV needs.

| Function | Out | Used for |
|---|---|---|
| `sample_small()` | rounded Gaussian, width `SIGMA` (signed, small) | errors `e`, `e1`, `e2` |
| `sample_binary()` | coefficients in {0, 1} | secret key `s`, ephemeral `u` |
| `sample_uniform()` | coefficients uniform in `[0, q)` | public-key part `a` |

`sample_small` returns signed values; callers reduce them mod q when needed.

### 4. `encoding.py`

- **In:** a message (list of N values in `[0, t)`), or a polynomial mod q.
- **Out:** the other one.

Moves a message between mod t and mod q.

| Function | In | Out |
|---|---|---|
| `encode(message)` | message mod t | `Delta * m mod q` |
| `decode(poly)` | polynomial mod q | `round(t * v / q) mod t`, per coefficient |

`decode` uses `round_div`, so with q = 40961 a coefficient decodes to 1
exactly when `10241 ≤ v ≤ 30720`. The hardware `decode.sv` uses the same two
thresholds.

### 5. `scheme.py`

- **In:** a message and keys.
- **Out:** keys, ciphertexts, decrypted messages.

The BFV scheme itself: key generation, encryption, decryption.

| Function | In | Out |
|---|---|---|
| `keygen()` | — | `public_key = (b, a)`, `secret_key = s` |
| `encrypt(message, public_key, u=None, e1=None, e2=None)` | message mod t, public key, optional noise | ciphertext `(c0, c1)` |
| `decrypt(ciphertext, secret_key)` | `(c0, c1)`, `s` | `(message, v)` |

```
keygen:   s binary, a uniform, e small,   b = -(a*s + e)          mod q
encrypt:  u binary, e1, e2 small,         c0 = b*u + e1 + Delta*m
                                          c1 = a*u + e2           mod q
decrypt:  v = c0 + c1*s = Delta*m + (small noise),   m = decode(v)
```

- **`u`, `e1`, `e2` are optional arguments.** Normally `encrypt` samples
  them. The test-vector generator (`fhe-bhv/data/gen_data.py`) samples them
  once and passes the same values to Python and to the hardware, so both
  encrypt with identical noise. Given `e1`, `e2` must already be reduced
  mod q.
- **`decrypt` also returns `v`**, the value before decoding, so the noise can
  be measured (`noise.py`) and the hardware's `v` compared.
- **`s` and `u` are binary**, which is why the hardware can compute `b*u`,
  `a*u` and `c1*s` with additions only.

### 6. `operations.py`

- **In:** ciphertexts, and relinearization keys for multiplication.
- **Out:** a ciphertext.

Homomorphic addition and multiplication.

| Function | In | Out |
|---|---|---|
| `ciphertext_add(ct1, ct2)` | two ciphertexts | `(c0 + d0, c1 + d1)` mod q: encrypts `m1 + m2 mod t` |
| `scale_raw_poly(poly)` | unreduced polynomial | `round(t * x / q) mod q` per coefficient |
| `ciphertext_mul(ct1, ct2, relin_keys)` | two ciphertexts, relin keys | ciphertext of `m1 * m2 mod t` |

Multiplication, step by step:

1. **Center** all four input polynomials to `(-q/2, q/2]` (`center_poly`), as
   in the FV paper. Multiplying the `[0, q)` values still decrypts, but the
   noise grows much faster.
2. **Tensor product** without reduction: `r0 = c0 d0`, `r1 = c0 d1 + c1 d0`,
   `r2 = c1 d1` (`poly_mul_raw`). Now `r0 + r1 s + r2 s²` holds about
   `Delta² m1 m2`.
3. **Scale** each by `t/q` and round (`scale_raw_poly`), which brings it back
   to `Delta m1 m2`, then reduce mod q.
4. **Relinearize** `(r0, r1, r2)` back to two components (`relin.py`).

In hardware, `ciphertext_add` is `fhe-bhv/rtl/bfv/ct_add.sv`; multiplication
is Python only.

### 7. `relin.py`

- **In:** the secret key (key generation), or a 3-component ciphertext and
  the keys.
- **Out:** relinearization keys, or a 2-component ciphertext.

Removes the `s²` term that multiplication creates.

| Function | In | Out |
|---|---|---|
| `relin_keygen(secret_key)` | `s` | list of `(b_i, a_i)`, one per digit |
| `decompose_poly(poly)` | polynomial mod q | its base-`BASE` digits, `levels` polynomials |
| `relinearize(c0, c1, c2, relin_keys)` | `(c0, c1, c2)`, keys | `(c0', c1')` |

- **Six digits.** `levels = ceil(log_BASE q)` = 6 for q = 40961, BASE = 8.
- **Key `i` encrypts `BASE^i * s²`:** `b_i = -a_i s - e + BASE^i s²`.
- **`relinearize`** splits `c2` into digits `D_i` (unsigned, in `[0, BASE)`)
  and adds `D_i * (b_i, a_i)` to `(c0, c1)`. Since `sum_i D_i BASE^i = c2`,
  the result decrypts like `c0 + c1 s + c2 s²`.

### 8. `noise.py`

- **In:** `v` from `decrypt`, and the message it should hold.
- **Out:** the noise, one signed value per coefficient.

How far a ciphertext is from failing. `measure_noise(v, expected_message)`
returns `centered_mod(v - Delta * m, q)` per coefficient. Decryption is
correct while every value stays within about `q/4` ≈ 10240.

### 9. `experiments.py`

- **In:** the base message and ciphertext, and the keys.
- **Out:** printed tables, one line per level: expected and decrypted
  message, noise per coefficient, max noise.

Three experiments that show how noise grows, and why bootstrapping is
needed. Each stops at the first level that decrypts wrong.

| Function | What it does | With `main.py` (seed 1, message `[1, 0, 1, 1]`) |
|---|---|---|
| `run_addition_test` | level L = L copies of the ciphertext added together; should decrypt to `L * m mod t` | does not fail within its 1000 levels: the noise reaches 8500 |
| `run_multiplication_test` | multiplies by the base ciphertext again at every level | fails at level 9 |
| `run_bootstrap_test` | the same, but runs the toy bootstrap whenever the max noise reaches 3000 | 4 toy bootstraps, all 30 levels decrypt |

The hardware repeats the addition experiment (`tb_add_until_fail.sv`) on the
generator's random message, and fails at exactly the level Python predicts
(891 for seed 1).

### 10. `bootstrap.py`

- **In:** a ciphertext, the public key **and the secret key**.
- **Out:** a fresh ciphertext of the same message.

A placeholder, not real bootstrapping. `bootstrap_toy` decrypts with the
secret key and encrypts again, so the noise resets. Real bootstrapping does
this *without* the secret key: that is what the TFHE part implements.

### 11. `main.py`

- **In:** a choice typed at the prompt (1, 2 or 3).
- **Out:** the chosen experiment's table.

Seeds the random generator, makes the keys, encrypts the message
`[1, 0, 1, 1]`, and runs the chosen experiment from `experiments.py`.

---

## TFHE: `fhe-golden/tfhe/`

The programmable bootstrap takes an LWE encryption of m and returns an LWE
encryption of f(m), with fresh noise, for any function f on the message
space:

```
LWE(m) under s  ─►  modulus switch  ─►  blind rotation  ─►  sample extract  ─►  key switch  ─►  LWE(f(m)) under s
   dim n            mod q -> mod 2N      n CMuxes on GLWE     dim k*N               dim n
```

```
fhe-golden/tfhe/
├── params.py         TINY and REAL parameter sets
├── arith.py          rounding, modulus switch, gadget decomposition
├── poly.py           negacyclic polynomials
├── sampling.py       random values
├── lwe.py            LWE ciphertexts, key switching
├── glwe.py           GLWE and GGSW ciphertexts, external product, CMux, sample extraction
├── bootstrap.py      keys, blind rotation, the full bootstrap
├── main.py           step-by-step demo
└── test_tfhe.py      tests
```

### 1. `params.py`

- **In:** nothing.
- **Out:** `TINY`, `REAL` (both `Params` objects) and `SEED`.

The two parameter sets, and every quantity derived from them.

| | n | N | k | q | p | σ_LWE | σ_GLWE | PBS decomposition | KS decomposition |
|---|---|---|---|---|---|---|---|---|---|
| `TINY` | 8 | 16 | 1 | 2^16 | 2 | 1 | 1 | 2^4 × 4 (exact) | 2^4 × 4 (exact) |
| `REAL` | 630 | 1024 | 1 | 2^32 | 4 | 2^17 | 2^7 | 2^7 × 3 | 2^2 × 8 |

- **The names.** `n`: LWE dimension (input and output of the bootstrap).
  `N`: GLWE ring degree. `k`: number of GLWE mask polynomials. `p`:
  plaintext modulus.
- **Padding bit.** `Delta = q / 2p`, so the phase stays in `[0, q/2)` and the
  blind rotation never hits the negacyclic sign flip. With p = 4, any
  2-input boolean gate is one bootstrap of `x + y`.
- **Boxes.** `box = N / p`: each message owns a box of N/p coefficients of
  the test polynomial.
- **Why TINY uses p = 2.** With N = 16 a box is 8 coefficients, and the
  modulus-switch error (standard deviation about 0.65 in units of 2N, for
  n = 8) needs the half box of 4 as margin.
- **TINY is exact.** Both decompositions use 4 × 4 = 16 bits, all of q, so
  with `noiseless()` the only approximation left is the modulus switch.
- **REAL** uses the original TFHE library gate-bootstrapping parameters:
  noise 2^-15 and 2^-25 of the torus, which are 2^17 and 2^7 in units of
  q = 2^32. Current lattice estimates put them a little under 128-bit
  security.
- **`Params.noiseless()`** returns the same set with all noise switched off.
- **`slot_bytes`, `ext_slot_bytes`** are sizes for the fast multiplier in
  `poly.py`.

Mirrored in hardware (TINY only) by `fhe-bhv/rtl/tfhe/tfhe_pkg.sv`.

### 2. `arith.py`

- **In:** integers mod q.
- **Out:** integers, or lists of signed digits.

Integer helpers: rounding, modulus switching, gadget decomposition.

| Function | In | Out |
|---|---|---|
| `round_div(a, b)` | integers, `b > 0` | `round(a / b)`, halves up |
| `centered(x, modulus)` | integer | representative in `(-modulus/2, modulus/2]` |
| `mod_switch(x, q, new_q)` | `x` mod q | `round(x * new_q / q) mod new_q` |
| `gadget(log_q, base_log, level)` | level `l` | `g_l = q / B^(l+1)` |
| `decompose(x, log_q, base_log, levels)` | `x` mod q | digits `d_0 .. d_(L-1)`, each in `[-B/2, B/2)`, most significant first |
| `recompose(digits, log_q, base_log)` | digits | `sum_l d_l g_l mod q` |

`decompose` first rounds `x` to its top `base_log * levels` bits, then cuts
that into base-B digits from the least significant end. A digit ≥ B/2
becomes `d - B` and carries 1 into the next digit. In hardware:
`decompose.sv`, `mod_switch.sv`.

### 3. `poly.py`

- **In:** polynomials (lists of N values mod q).
- **Out:** polynomials.

Negacyclic polynomial arithmetic in `Z_q[X] / (X^N + 1)`.

| Function | In | Out |
|---|---|---|
| `poly_zero(N)` | N | the zero polynomial |
| `poly_add(a, b, q)`, `poly_sub(a, b, q)` | two polynomials | sum, difference mod q |
| `monomial_mul(poly, e, q)` | polynomial, exponent `e` | `X^e * poly` |
| `poly_mul_schoolbook(a, b, q)` | two polynomials | negacyclic product, the obvious way |
| `poly_mul(a, b, q, slot_bytes)` | two polynomials | the same product, fast |

- **`monomial_mul` is a rotation.** Coefficient i moves to i + e, and the
  ones that wrap past N come back negated (`X^N = -1`). For `N ≤ e < 2N`,
  rotate by `e - N` and negate everything. No multiplier: in hardware
  (`monomial_mul.sv`) it is muxes and sign flips.
- **`poly_mul` is a software speed trick.** It packs each polynomial into one
  big integer (Kronecker substitution) so that Python's own big-integer
  multiplication does the work. It gives the same result as
  `poly_mul_schoolbook`, and the tests check that. `pack`,
  `unpack_negacyclic` and their signed versions are its helpers.

### 4. `sampling.py`

- **In:** a count (and a width).
- **Out:** a list of that many values.

Uniform, binary and Gaussian samples.

| Function | Out |
|---|---|
| `sample_uniform(count, log_q)` | values uniform in `[0, 2^log_q)` |
| `sample_binary(count)` | values in {0, 1}: secret keys |
| `sample_gaussian(count, sigma, q)` | rounded Gaussian of width `sigma`, mod q; all zeros when `sigma = 0` |

### 5. `lwe.py`

- **In:** a message in `[0, p)` and a binary key `s` of dimension n.
- **Out:** LWE ciphertexts `(a, b)`, decrypted messages, noise values.

LWE encryption, and key switching from one LWE key to another.

```
ciphertext (a, b):   b = <a, s> + Delta*m + e   (mod q)
phase:               b - <a, s> = Delta*m + e
decrypt:             round(phase / Delta) mod 2p
```

| Function | In | Out |
|---|---|---|
| `lwe_keygen(n)` | n | binary key `s` |
| `encode(m, params)`, `decode(phase, params)` | message / phase | `Delta * m` / `round(phase / Delta) mod 2p` |
| `lwe_encrypt(m, s, params)` | message, key | `(a, b)` |
| `lwe_encrypt_raw(mu, s, params, sigma)` | already encoded value | `(a, b)` |
| `lwe_phase(ct, s, q)` | ciphertext, key | `b - <a, s> mod q` |
| `lwe_decrypt(ct, s, params)` | ciphertext, key | message |
| `lwe_noise(ct, s, m, params)` | ciphertext, key, expected m | signed error |
| `lwe_trivial(mu, n)` | encoded value | `(0, mu)`: noiseless, no key needed |
| `lwe_add`, `lwe_sub` | two ciphertexts | their sum, difference |
| `ks_keygen(s_in, s_out, params)` | two keys | key switching key `ksk[j][l] = LWE_s_out(s_in[j] * g_l)` |
| `keyswitch(ct, ksk, params)` | ciphertext under `s_in` | ciphertext under `s_out`, same message |

`keyswitch` decomposes every mask entry `a_j` into digits `d_(j,l)` and
computes `(0, b) - sum_(j,l) d_(j,l) * ksk[j][l]`. The phase stays the same,
up to the key's noise times the digits. In the bootstrap this goes from the
extracted key (dimension k·N) back to `s` (dimension n). In hardware:
`keyswitch_seq.sv`.

### 6. `glwe.py`

- **In:** polynomials and a GLWE key `S` (k binary polynomials).
- **Out:** GLWE and GGSW ciphertexts, and the results of the operations on
  them.

The ring ciphertexts the blind rotation works on, the external product and
CMux, and sample extraction.

```
GLWE ciphertext (A, B):   B = sum_i A_i * S_i + M + E,   phase = B - sum_i A_i * S_i = M + E
GGSW(mu):                 (k+1) * level GLWE encryptions of 0, with mu * g_l added to one component
```

| Function | In | Out |
|---|---|---|
| `glwe_keygen(params)` | — | key `S` |
| `glwe_encrypt(M, S, params)` | encoded polynomial M | `(A, B)` |
| `glwe_phase`, `glwe_decrypt` | ciphertext, key | phase polynomial / decoded message per coefficient |
| `glwe_trivial(M, params)` | polynomial | `(0, M)` |
| `glwe_add`, `glwe_sub` | two ciphertexts | sum, difference |
| `glwe_rotate(ct, e, q)` | ciphertext, exponent | `X^e` times every component |
| `ggsw_encrypt(mu, S, params)` | small integer mu (a key bit) | a `GGSW` object (its rows) |
| `decompose_poly(poly, params)` | polynomial | `level` polynomials of signed digits |
| `external_product(ggsw, ct, params)` | GGSW(mu), GLWE(M) | GLWE(mu · M) |
| `cmux(ggsw_bit, ct0, ct1, params)` | GGSW(bit), two GLWEs | GLWE of `ct1` if bit = 1, else `ct0` |
| `extracted_key(S)` | GLWE key | the k·N key bits in one list |
| `sample_extract(ct, params)` | GLWE(M) | LWE of `M_0` under the extracted key |

- **External product.** Decompose every coefficient of `A` and `B` into
  digit polynomials `D_r`, then output `sum_r D_r * row_r`. Its phase is
  `mu * M` plus a small error. The input's own noise is *not* multiplied
  up, which is why the bootstrap's output noise does not depend on its
  input noise.
- **CMux** is `ct0 + GGSW(bit) ⊡ (ct1 - ct0)`.
- **Sample extraction adds no noise.** The LWE mask is `A_i[0]` for j = 0 and
  `-A_i[N - j]` for j ≥ 1, and `b = B[0]`.

In hardware: `external_product_seq.sv`, `cmux_seq.sv`, `sample_extract.sv`.

### 7. `bootstrap.py`

- **In:** an LWE ciphertext of m under `s`, a function f, and the keys.
- **Out:** an LWE ciphertext of f(m) under `s`, with fresh noise.

The full programmable bootstrap.

| Function | In | Out |
|---|---|---|
| `Keys(params)` | a parameter set | all keys: `s`, `S`, `s_big` (secret); `bsk`, `ksk` (public) |
| `mod_switch_lwe(ct, params)` | LWE ciphertext mod q | `(a~, b~)` mod 2N |
| `test_polynomial(f, params)` | function f | `v`, with `v[j] = Delta * f(j // box)` |
| `blind_rotate(a_ms, b_ms, v, bsk, params, trace=None)` | switched ciphertext, v, bootstrapping key | GLWE of `X^-(phase~ + h) * v` |
| `programmable_bootstrap(ct, f, keys, params, trace=None)` | LWE(m), f, keys | LWE(f(m)) |
| `bootstrap(ct, keys, params)` | LWE(m), keys | LWE(m) with fresh noise (f = identity) |

The four steps:

1. **Modulus switch:** `(a, b) mod q → (a~, b~) mod 2N`. The phase
   `b~ - <a~, s>` is now close to `m · N/p`.
2. **Blind rotation:** start from `ACC = X^-(b~ + h) · v` with
   `h = N/(2p)` (half a box, for rounding), then for each i
   `ACC = CMux(bsk[i], ACC, X^(a~_i) · ACC)`. The bootstrapping key
   `bsk[i]` is a GGSW encryption of `s_i`, so in the end
   `ACC = X^-(phase~ + h) · v`. A step with `a~_i = 0` is skipped, since
   that CMux would choose between two equal values.
3. **Sample extract:** coefficient 0 of ACC is `v[phase~ + h] = Delta · f(m)`.
4. **Key switch:** back from dimension k·N to `s`, dimension n.

**`trace`** records every intermediate value: the switched ciphertext, `v`,
ACC after every step, the extracted LWE and the output. In hardware:
`bootstrap_seq.sv`.

### 8. `main.py`

- **In:** `tiny`, `tiny --noiseless` or `real` on the command line.
- **Out:** a printed walkthrough.

A demo of one bootstrap, step by step (`tiny`) or at full size (`real`).

`python main.py tiny --noiseless` prints every step with no noise and both
decompositions exact, so the modulus switch is the only approximation left:

1. **Modulus switch.** `a~_i = round(a_i · 32 / 65536)`, and
   `phase~ = b~ - <a~, s> mod 32`, close to `m · N/p`.
2. **Test polynomial** `v_j = Delta · f(floor(j / 8))`. For NOT this is eight
   1Δ then eight 0Δ.
3. **Blind rotation.** ACC starts as the trivial GLWE `(0, X^-(b~+h) · v)`
   with h = 4, and step i multiplies its phase by `X^(a~_i)` when `s_i = 1`.
   The demo decrypts ACC after every step and compares it with the predicted
   `X^t · v`. A rotation past N wraps around negated, which is where the
   −1Δ entries come from.
4. **Sample extract.** Takes the constant coefficient, `v[phase~ + h] =
   Delta · f(m)`.
5. **Key switch.** Back to dimension 8, with the same phase.

`python main.py real` times key generation at n = 630, N = 1024, then
bootstraps every message m in [0, 4) with f(m) = m^2 mod 4 and prints the
time and output noise of each. Last it evaluates `(x AND y) XOR z`, each
gate one bootstrap of the sum of its inputs.

### 9. `test_tfhe.py`

- **In:** nothing (`--real` adds the real-parameter test).
- **Out:** `ok` per test, then `all 12 tests passed`; an assertion error on
  the first failure.

Tests for every layer, from the decomposition up to the full bootstrap.

| Test | Checks |
|---|---|
| `test_decompose_exact_tiny`, `test_decompose_approx_real` | digits in range, recompose gives x back (exactly at TINY, within the rounding bound at REAL) |
| `test_poly_mul`, `test_monomial_mul` | fast multiplication = schoolbook; `X^e` rotation |
| `test_lwe`, `test_glwe` | encrypt / decrypt round trips |
| `test_external_product_and_cmux` | external product gives `mu · M`, CMux picks the right input |
| `test_sample_extract` | extracted LWE decrypts to coefficient 0 |
| `test_keyswitch_noiseless_exact` | with no noise, the key switch keeps the phase exactly |
| `test_pbs_tiny_noiseless_exact` | the walkthrough above, every equality asserted exactly |
| `test_pbs_tiny_noisy` | bootstraps with noise decrypt to f(m) |
| `test_pbs_tiny_chain` | the same ciphertext bootstrapped 30 times in a row |
| `test_pbs_real` (`--real`) | real parameters: f(m) = m^2 mod 4 for every m, and the gates AND and XOR on all inputs |

---

## Noise, timing and notes for hardware

- **Output noise at REAL** is 2^22 to 2^25 (the noise formulas give a
  standard deviation of about 2^23.5). Decryption fails only beyond
  `Delta/2` = 2^28.
- **The output noise is the same whatever the input noise**, because the
  external product does not multiply the GLWE's noise. That fixed output
  noise is what makes bootstraps composable (`test_pbs_tiny_chain`).
- **Timing at REAL, pure Python:** key generation takes about 25 s and one
  bootstrap about 17 s, mostly in the external product.
- **q is a power of two in TFHE.** Reduction mod q is free (drop the high
  bits) and decomposition is bit slicing. There is no NTT-friendly prime
  here, unlike BFV (q = 40961): an FPGA would use an FFT, as TFHE does, or
  switch to an NTT prime. The golden model computes exact negacyclic
  products, so it is the reference either way. The hardware in this project
  uses TINY and schoolbook products.
- **Signed digits** in `[-B/2, B/2)`, rounded to the top
  `base_log · level` bits, as in TFHE. The hardware stores them as 4-bit
  two's complement.

---

## References

- J. Fan and F. Vercauteren, *Somewhat Practical Fully Homomorphic
  Encryption*, IACR ePrint 2012/144.
- I. Chillotti, N. Gama, M. Georgieva and M. Izabachène, *TFHE: Fast Fully
  Homomorphic Encryption over the Torus*, Journal of Cryptology 33, 2020.
- I. Chillotti, M. Joye and P. Paillier, *Programmable Bootstrapping Enables
  Efficient Homomorphic Inference of Deep Neural Networks*, CSCML 2021.
- M. Joye, *Guide to Fully Homomorphic Encryption over the [Discretized]
  Torus*, IACR ePrint 2021/1402.

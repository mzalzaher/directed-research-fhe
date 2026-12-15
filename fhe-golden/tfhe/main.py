import random
import sys
import time

from params import TINY, REAL, SEED
from arith import centered
from poly import monomial_mul
from lwe import lwe_encrypt, lwe_decrypt, lwe_phase, lwe_noise, lwe_add
from glwe import glwe_phase
from bootstrap import Keys, programmable_bootstrap


# ------------------------------------------------------------
# TFHE programmable bootstrapping demo
# ------------------------------------------------------------
#
#     python main.py tiny              n = 8, N = 16: every step printed
#     python main.py tiny --noiseless  same, with no noise: values are exact
#     python main.py real              n = 630, N = 1024: timing and noise


def in_delta(x, params):
    """
    x as a multiple of Delta, for printing: exact when noiseless.
    """

    c = centered(x, params.q)

    if c % params.Delta == 0:
        return f"{c // params.Delta}D"

    return f"{c / params.Delta:+.3f}D"


def poly_in_delta(poly, params):

    return "[" + " ".join(in_delta(x, params) for x in poly) + "]"


def demo_tiny(noiseless):

    p = TINY.noiseless() if noiseless else TINY

    print(p)
    print()

    keys = Keys(p)

    print(f"LWE key s        = {keys.s}")
    print(f"GLWE key S_0     = {keys.S[0]}")
    print()

    m = 1
    f = lambda x: 1 - x     # NOT

    ct = lwe_encrypt(m, keys.s, p)

    a, b = ct

    print(f"Encrypt m = {m}, Delta = {p.Delta}")
    print(f"  a = {a}")
    print(f"  b = {b}")
    print(f"  phase b - <a,s> = {lwe_phase(ct, keys.s, p.q)} = {in_delta(lwe_phase(ct, keys.s, p.q), p)}")
    print()

    trace = {}

    out = programmable_bootstrap(ct, f, keys, p, trace)

    # 1. Modulus switch
    a_ms = trace["a_ms"]
    b_ms = trace["b_ms"]
    two_N = 2 * p.N
    h = p.box // 2

    phase_ms = (b_ms - sum(x * y for x, y in zip(a_ms, keys.s))) % two_N

    print(f"1. Modulus switch to 2N = {two_N}: x -> round(x * {two_N} / {p.q})")
    print(f"  a~ = {a_ms}")
    print(f"  b~ = {b_ms}")
    print(f"  phase~ = b~ - <a~,s> mod {two_N} = {phase_ms}"
          f"   (ideal m * N/p = {m * p.box}, error {centered(phase_ms - m * p.box, two_N)})")
    print()

    # 2. Test polynomial and blind rotation
    print(f"2. Test polynomial for f = NOT, box N/p = {p.box}, half box h = {h}")
    print(f"  v = {poly_in_delta(trace['v'], p)}")
    print()

    print(f"  Blind rotation. ACC starts as the trivial GLWE X^-(b~ + h) * v")
    print(f"  = X^-{(b_ms + h) % two_N} * v. Each step i multiplies the phase by")
    print(f"  X^(a~_i) if s_i = 1. Shown: phase of ACC (decrypted with S).")
    print()

    expected_t = -(b_ms + h)

    for idx, (label, acc) in enumerate(trace["acc"]):

        if idx > 0:
            i = idx - 1
            expected_t += a_ms[i] * keys.s[i]
            info = f"s_{i} = {keys.s[i]}, a~_{i} = {a_ms[i]:2d}"

        else:
            info = " " * 20

        phase = glwe_phase(acc, keys.S, p)
        expected = monomial_mul(trace["v"], expected_t, p.q)

        ok = "exact" if phase == expected else "noisy"

        print(f"  {label:7s} {info}  X^{expected_t % two_N:2d} * v = {poly_in_delta(phase, p)}  ({ok})")

    print()
    print(f"  Final ACC = X^-(phase~ + h) * v = X^-{phase_ms + h} * v, so its constant")
    print(f"  coefficient is v[{phase_ms + h}] = Delta * f({(phase_ms + h) // p.box})")
    print()

    # 3. Sample extract
    big = trace["extracted"]
    print(f"3. Sample extract (LWE of dimension k*N = {p.k * p.N} under S's coefficients)")
    print(f"  phase = {in_delta(lwe_phase(big, keys.s_big, p.q), p)}")
    print()

    # 4. Key switch
    print(f"4. Key switch back to s (dimension n = {p.n})")
    print(f"  a = {out[0]}")
    print(f"  b = {out[1]}")
    print(f"  phase = {in_delta(lwe_phase(out, keys.s, p.q), p)}")
    print(f"  decrypt = {lwe_decrypt(out, keys.s, p)}   (expected f({m}) = {f(m)})")
    print()

    # All messages, a few functions
    functions = {
        "identity": lambda x: x,
        "NOT":      lambda x: 1 - x,
        "zero":     lambda x: 0,
    }

    print("All inputs:")

    for name, g in functions.items():

        results = []

        for x in range(p.p):

            r = lwe_decrypt(programmable_bootstrap(lwe_encrypt(x, keys.s, p), g, keys, p), keys.s, p)
            results.append(f"{x} -> {r}")

            assert r == g(x)

        print(f"  {name:8s}  " + ", ".join(results))


def demo_real():

    p = REAL

    print(p)
    print()

    start = time.time()
    keys = Keys(p)
    print(f"Key generation: {time.time() - start:.1f} s "
          f"(BSK: {p.n} GGSWs, KSK: {p.k * p.N} x {p.ks_level} LWEs)")
    print()

    half_delta = p.Delta.bit_length() - 2

    square = lambda x: (x * x) % p.p

    print("PBS with f(m) = m^2 mod 4. Input noise is fresh (sigma 2^17);")
    print(f"decryption fails beyond Delta/2 = 2^{half_delta}.")
    print()

    for m in range(p.p):

        ct = lwe_encrypt(m, keys.s, p)

        start = time.time()
        out = programmable_bootstrap(ct, square, keys, p)
        elapsed = time.time() - start

        n_in = lwe_noise(ct, keys.s, m, p)
        n_out = lwe_noise(out, keys.s, square(m), p)

        print(f"  m = {m}: decrypt {lwe_decrypt(out, keys.s, p)} (want {square(m)}), "
              f"noise in 2^{abs(n_in).bit_length()}, out 2^{abs(n_out).bit_length()}, "
              f"{elapsed:.1f} s")

    print()
    print("Gates as one PBS of x + y (x, y in {0,1}): AND, then XOR of the result")

    x, y, z = 1, 1, 0

    cx = lwe_encrypt(x, keys.s, p)
    cy = lwe_encrypt(y, keys.s, p)
    cz = lwe_encrypt(z, keys.s, p)

    AND = lambda s: 1 if s == 2 else 0
    XOR = lambda s: 1 if s == 1 else 0

    c_and = programmable_bootstrap(lwe_add(cx, cy, p.q), AND, keys, p)
    c_out = programmable_bootstrap(lwe_add(c_and, cz, p.q), XOR, keys, p)

    print(f"  ({x} AND {y}) XOR {z} = {lwe_decrypt(c_out, keys.s, p)} "
          f"(want {(x & y) ^ z}), noise 2^{abs(lwe_noise(c_out, keys.s, (x & y) ^ z, p)).bit_length()}")


def main():

    random.seed(SEED)

    args = sys.argv[1:]

    which = args[0] if args and not args[0].startswith("--") else "tiny"

    if which == "tiny":
        demo_tiny("--noiseless" in args)

    elif which == "real":
        demo_real()

    else:
        print(__doc__ or "usage: python main.py [tiny [--noiseless] | real]")


if __name__ == "__main__":
    main()

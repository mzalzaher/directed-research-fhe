import random
import sys
import time

from params import TINY, REAL, SEED
from arith import decompose, recompose, centered
from poly import poly_mul, poly_mul_schoolbook, monomial_mul
from sampling import sample_uniform
from lwe import (lwe_encrypt, lwe_decrypt, lwe_phase, lwe_noise, lwe_add,
                 encode, lwe_keygen, ks_keygen, keyswitch, lwe_encrypt_raw)
from glwe import (glwe_keygen, glwe_encrypt, glwe_decrypt, glwe_phase,
                  ggsw_encrypt, external_product, cmux, sample_extract, extracted_key)
from bootstrap import Keys, mod_switch_lwe, test_polynomial, programmable_bootstrap


# ------------------------------------------------------------
# Tests
# ------------------------------------------------------------
#
#     python test_tfhe.py          tiny parameters only (a few seconds)
#     python test_tfhe.py --real   also the real parameters (a few minutes)


def random_message_poly(params):

    return [random.randrange(params.p) for _ in range(params.N)]


def encode_poly(M, params):

    return [encode(m, params) for m in M]


def phase_mod_2N(a_ms, b_ms, s, params):
    """
    b~ - <a~, s> mod 2N: the phase after modulus switching (needs the key).
    """

    two_N = 2 * params.N

    return (b_ms - sum(x * y for x, y in zip(a_ms, s))) % two_N


# --- arithmetic ---------------------------------------------

def test_decompose_exact_tiny():
    """
    4 x 4 bits = all 16 bits: decomposition must be exact for every x.
    """

    p = TINY

    for x in range(p.q):

        digits = decompose(x, p.log_q, p.pbs_base_log, p.pbs_level)

        assert all(-8 <= d < 8 for d in digits)
        assert recompose(digits, p.log_q, p.pbs_base_log) == x


def test_decompose_approx_real():
    """
    3 x 7 = 21 of 32 bits: error at most q / (2 B^level) = 2^10.
    """

    p = REAL

    bound = p.q >> (p.pbs_base_log * p.pbs_level + 1)

    for _ in range(20000):

        x = random.randrange(p.q)

        digits = decompose(x, p.log_q, p.pbs_base_log, p.pbs_level)

        assert all(-64 <= d < 64 for d in digits)

        err = centered(recompose(digits, p.log_q, p.pbs_base_log) - x, p.q)

        assert abs(err) <= bound


def test_poly_mul():

    for p in (TINY, REAL):

        trials = 50 if p is TINY else 2

        for _ in range(trials):

            a = sample_uniform(p.N, p.log_q)
            b = sample_uniform(p.N, p.log_q)

            assert poly_mul(a, b, p.q, p.slot_bytes) == poly_mul_schoolbook(a, b, p.q)


def test_monomial_mul():

    p = TINY

    a = sample_uniform(p.N, p.log_q)

    for e in range(-2 * p.N, 2 * p.N):

        # X^e as a polynomial: +-1 at position e mod N
        r = e % (2 * p.N)
        mono = [0] * p.N
        mono[r % p.N] = 1 if r < p.N else p.q - 1

        assert monomial_mul(a, e, p.q) == poly_mul_schoolbook(a, mono, p.q)


# --- LWE / GLWE ---------------------------------------------

def test_lwe():

    for p in (TINY, REAL):

        s = lwe_keygen(p.n)

        for m in range(p.p):

            ct = lwe_encrypt(m, s, p)

            assert lwe_decrypt(ct, s, p) == m


def test_glwe():

    for p in (TINY, REAL):

        S = glwe_keygen(p)

        M = random_message_poly(p)

        ct = glwe_encrypt(encode_poly(M, p), S, p)

        assert glwe_decrypt(ct, S, p) == M


def test_external_product_and_cmux():

    p = TINY

    S = glwe_keygen(p)

    M0 = random_message_poly(p)
    M1 = random_message_poly(p)

    ct0 = glwe_encrypt(encode_poly(M0, p), S, p)
    ct1 = glwe_encrypt(encode_poly(M1, p), S, p)

    for bit in (0, 1):

        g = ggsw_encrypt(bit, S, p)

        prod = external_product(g, ct1, p)

        assert glwe_decrypt(prod, S, p) == [bit * m for m in M1]

        assert glwe_decrypt(cmux(g, ct0, ct1, p), S, p) == (M1 if bit else M0)


def test_sample_extract():
    """
    Extracted phase is exactly coefficient 0 of the GLWE phase.
    """

    for p in (TINY, REAL):

        S = glwe_keygen(p)

        ct = glwe_encrypt(encode_poly(random_message_poly(p), p), S, p)

        lwe = sample_extract(ct, p)

        assert lwe_phase(lwe, extracted_key(S), p.q) == glwe_phase(ct, S, p)[0]


def test_keyswitch_noiseless_exact():
    """
    Noiseless and exact decomposition: key switching keeps the phase exactly.
    """

    p = TINY.noiseless()

    s_in = lwe_keygen(p.k * p.N)
    s_out = lwe_keygen(p.n)

    ksk = ks_keygen(s_in, s_out, p)

    for _ in range(50):

        mu = random.randrange(p.q)

        ct = lwe_encrypt_raw(mu, s_in, p, 0)

        out = keyswitch(ct, ksk, p)

        assert lwe_phase(out, s_out, p.q) == mu


# --- bootstrap ----------------------------------------------

FUNCTIONS_P2 = {
    "identity": lambda m: m,
    "not":      lambda m: 1 - m,
    "zero":     lambda m: 0,
    "one":      lambda m: 1,
}


def test_pbs_tiny_noiseless_exact():
    """
    With no noise and exact decompositions, every step can be predicted:

        ACC after blind rotation = X^-(phase~ + h) * v    exactly
        extracted LWE phase      = v[phase~ + h]          exactly
        output phase             = v[phase~ + h]          exactly
    """

    p = TINY.noiseless()

    keys = Keys(p)

    h = p.box // 2

    for _ in range(10):

        for name, f in FUNCTIONS_P2.items():

            for m in range(p.p):

                ct = lwe_encrypt(m, keys.s, p)

                trace = {}

                out = programmable_bootstrap(ct, f, keys, p, trace)

                t = phase_mod_2N(trace["a_ms"], trace["b_ms"], keys.s, p) + h

                expected_acc = monomial_mul(trace["v"], -t, p.q)

                _, acc = trace["acc"][-1]

                assert glwe_phase(acc, keys.S, p) == expected_acc

                assert lwe_phase(trace["extracted"], keys.s_big, p.q) == expected_acc[0]

                assert lwe_phase(out, keys.s, p.q) == expected_acc[0]

                # And it is the right value, as long as the modulus
                # switch error stayed inside the half box
                if abs(centered(t - h - m * p.box, 2 * p.N)) < h:

                    assert lwe_decrypt(out, keys.s, p) == f(m), (name, m)


def test_pbs_tiny_noisy():

    p = TINY

    keys = Keys(p)

    trials = 0
    failures = 0

    for _ in range(25):

        for name, f in FUNCTIONS_P2.items():

            for m in range(p.p):

                ct = lwe_encrypt(m, keys.s, p)

                out = programmable_bootstrap(ct, f, keys, p)

                trials += 1

                if lwe_decrypt(out, keys.s, p) != f(m):
                    failures += 1

    assert failures == 0, f"{failures} / {trials} bootstraps failed"


def test_pbs_tiny_chain():
    """
    Bootstrap the output of a bootstrap, many times: noise must not grow.
    """

    p = TINY

    keys = Keys(p)

    ct = lwe_encrypt(1, keys.s, p)

    for i in range(30):

        ct = programmable_bootstrap(ct, FUNCTIONS_P2["not"], keys, p)

        # Started at 1, NOT applied i + 1 times
        expected = 0 if i % 2 == 0 else 1

        assert lwe_decrypt(ct, keys.s, p) == expected


def test_pbs_real():

    p = REAL

    start = time.time()
    keys = Keys(p)
    print(f"    keygen {time.time() - start:.1f} s")

    square = lambda m: (m * m) % p.p

    for m in range(p.p):

        ct = lwe_encrypt(m, keys.s, p)

        start = time.time()
        out = programmable_bootstrap(ct, square, keys, p)
        elapsed = time.time() - start

        noise = lwe_noise(out, keys.s, square(m), p)

        print(f"    m = {m}: f(m) = {square(m)}, got {lwe_decrypt(out, keys.s, p)}, "
              f"noise 2^{abs(noise).bit_length()} (Delta/2 = 2^{p.Delta.bit_length() - 2}), "
              f"{elapsed:.1f} s")

        assert lwe_decrypt(out, keys.s, p) == square(m)

    # Gates: one bootstrap of x + y
    gates = {
        "AND": lambda s: 1 if s == 2 else 0,
        "XOR": lambda s: 1 if s == 1 else 0,
    }

    for x in (0, 1):
        for y in (0, 1):

            cx = lwe_encrypt(x, keys.s, p)
            cy = lwe_encrypt(y, keys.s, p)

            for name, f in gates.items():

                out = programmable_bootstrap(lwe_add(cx, cy, p.q), f, keys, p)

                want = (x & y) if name == "AND" else (x ^ y)

                assert lwe_decrypt(out, keys.s, p) == want, (name, x, y)


# ------------------------------------------------------------
# Runner
# ------------------------------------------------------------

def main():

    random.seed(SEED)

    tests = [
        test_decompose_exact_tiny,
        test_decompose_approx_real,
        test_poly_mul,
        test_monomial_mul,
        test_lwe,
        test_glwe,
        test_external_product_and_cmux,
        test_sample_extract,
        test_keyswitch_noiseless_exact,
        test_pbs_tiny_noiseless_exact,
        test_pbs_tiny_noisy,
        test_pbs_tiny_chain,
    ]

    if "--real" in sys.argv:
        tests.append(test_pbs_real)

    for test in tests:

        start = time.time()
        print(f"{test.__name__} ...")
        test()
        print(f"  ok ({time.time() - start:.1f} s)")

    print(f"\nall {len(tests)} tests passed")


if __name__ == "__main__":
    main()

# ------------------------------------------------------------
# Write TFHE test vectors for the hardware
# ------------------------------------------------------------
#
#     python data/tfhe/gen_tfhe_data.py      # from fhe-bhv/; seed = params.SEED
#     python data/tfhe/gen_tfhe_data.py 7    # this seed
#
# Uses the TFHE golden model in ../../../fhe-golden/tfhe with the TINY
# parameters (n = 8, N = 16, q = 2^16). Python makes the keys and the
# ciphertexts; the hardware is checked against Python's outputs. Only the
# files that tb/tfhe/tb_bootstrap_seq.sv and the design (the key ROMs and
# rtl/board/nexys_a7_top.sv) read are written, in two folders next to this
# script:
#
# data/tfhe/input/   what the hardware reads: keys and inputs
#   lwe_s.hex       LWE secret key s, n bits
#   br_bsk_a.hex    bootstrapping key Keys(TINY).bsk: the n GGSWs bsk[i] =
#                   GGSW(s_i), rows' A (k = 1), line (i*R + r)*N + j, row
#                   r = c*L + l (R = (k+1)*L = 8 rows). Read by bsk_rom.sv
#   br_bsk_b.hex    their B, same layout
#   ks_ksk_a.hex    key switching key Keys(TINY).ksk (extracted key -> lwe_s):
#                   row r = j*L + l (L = ks_level = 4) encrypts S_j * g_l;
#                   line r*n + i is a[i] of row r (k*N*L = 64 rows). Read by
#                   ksk_rom.sv
#   ks_ksk_b.hex    the rows' bodies, line r
#   bs_v.hex        the test polynomials of f = identity and f = NOT, line
#                   f*N + j
#   bs_m.hex        the message of each of NUM_BS = 10 fresh LWE inputs under
#                   lwe_s (BS_CASES: both messages, both functions, some with
#                   extra noise added to b)
#   bs_f.hex        the function of each: 0 = identity, 1 = NOT
#   bs_in_a.hex     the inputs' masks, line c*n + i
#   bs_in_b.hex     their bodies (extra noise included), one per input
#   bs_ch_in_a.hex  the chain's input: a noisy m = 1, mask, line i.
#                   nexys_a7_top starts from it and runs the chain itself
#   bs_ch_in_b.hex  its body
#
# data/tfhe/golden/  Python's results, which the hardware must match
#   bs_fm.hex       f(m), the message of each bootstrap output
#   bs_out_a.hex    Python's programmable_bootstrap(input c): mask, line c*n + i
#   bs_out_b.hex    its body, one per input
#   bs_ch_out_a.hex the chain: BS_CHAIN = 4 bootstraps, each of the previous
#                   output (f = identity), link t = 1..4 at line (t-1)*n + i
#   bs_ch_out_b.hex their bodies, line t-1
#
# Format: one value per line, value 0 first, in hex, after a // header.
# Keys(TINY) is drawn first, so the inputs depend on the full key
# generation (bootstrapping and key switching keys too), as in the model.

import random
import sys
from pathlib import Path

OUT = Path(__file__).resolve().parent                       # fhe-bhv/data/tfhe
INPUT_DIR = OUT / "input"                                   # read by the hardware
GOLDEN_DIR = OUT / "golden"                                 # Python's results
GOLDEN = {"bs_fm", "bs_out_a", "bs_out_b", "bs_ch_out_a", "bs_ch_out_b"}
TFHE = OUT.parent.parent.parent / "fhe-golden" / "tfhe"     # the golden model

# Only the tfhe folder: fhe-golden/ itself has BFV modules of the same names
sys.path.insert(0, str(TFHE))

from params import TINY, SEED                               # noqa: E402
from lwe import lwe_encrypt, lwe_decrypt                    # noqa: E402
from bootstrap import Keys, test_polynomial                 # noqa: E402
from bootstrap import programmable_bootstrap                # noqa: E402

PARAMS = TINY
# bootstrap: (m, function, extra noise added to b), function 0 = identity, 1 = NOT.
# NUM_BS = 10 in tb/tfhe/tb_bootstrap_seq.sv. The extra noise (up to 4000 of Delta/2
# = 8192) plus the modulus-switch rounding must stay below half a box.
BS_F = [lambda m: m, lambda m: 1 - m]
BS_CASES = [(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0),
            (0, 0, 3000), (1, 0, -3000), (1, 1, 3000), (0, 1, -3000),
            (1, 0, 4000), (0, 0, -4000)]
BS_CHAIN = 4                    # NUM_CHAIN in tb/tfhe/tb_bootstrap_seq.sv
BS_CHAIN_NOISE = 4000           # extra noise on the chain's first input


def write_values(name, values, bound, seed, what):

    digits = max(1, ((bound - 1).bit_length() + 3) // 4)

    folder = GOLDEN_DIR if name in GOLDEN else INPUT_DIR

    with open(folder / f"{name}.hex", "w", newline="\n") as f:

        f.write(f"// {name}: {what}; {PARAMS.name} n={PARAMS.n} N={PARAMS.N} "
                f"q=2^{PARAMS.log_q} seed={seed}, written by fhe-bhv/data/tfhe/gen_tfhe_data.py\n")

        for x in values:

            assert 0 <= x < bound, f"{name}: {x} not in [0, {bound})"

            f.write(f"{x:0{digits}x}\n")


def main():

    seed = int(sys.argv[1], 0) if len(sys.argv) > 1 else SEED

    random.seed(seed)

    INPUT_DIR.mkdir(exist_ok=True)
    GOLDEN_DIR.mkdir(exist_ok=True)

    keys = Keys(PARAMS)
    q = PARAMS.q
    rows = (PARAMS.k + 1) * PARAMS.pbs_level

    # The keys, for the ROMs
    write_values("lwe_s", keys.s, 2, seed, "LWE secret key")
    write_values("br_bsk_a", [x for G in keys.bsk for (A, _) in G.rows for x in A[0]], q, seed,
                 f"bsk[i] = GGSW(lwe_s[i]) rows' A (k = 1), line (i*{rows} + r)*N + j")
    write_values("br_bsk_b", [x for G in keys.bsk for (_, B) in G.rows for x in B], q, seed,
                 f"bsk[i] rows' B, line (i*{rows} + r)*N + j")

    ks_rows = [row for rows_j in keys.ksk for row in rows_j]
    assert len(ks_rows) == PARAMS.k * PARAMS.N * PARAMS.ks_level
    write_values("ks_ksk_a", [x for a, _ in ks_rows for x in a], q, seed,
                 f"ksk rows' masks, row r = j*{PARAMS.ks_level} + l, line r*{PARAMS.n} + i")
    write_values("ks_ksk_b", [b for _, b in ks_rows], q, seed,
                 f"ksk rows' bodies, line r = j*{PARAMS.ks_level} + l")

    # Bootstrap, all four steps: fresh LWE inputs, some with extra noise on
    # b, each bootstrapped with f = identity or f = NOT (one test polynomial
    # per function)
    bs_v = [test_polynomial(f, PARAMS) for f in BS_F]

    bs_cases = []
    for m, f_idx, extra in BS_CASES:
        a, b = lwe_encrypt(m, keys.s, PARAMS)
        ct = (a, (b + extra) % q)
        out = programmable_bootstrap(ct, BS_F[f_idx], keys, PARAMS)
        fm = BS_F[f_idx](m) % PARAMS.p
        assert lwe_decrypt(ct, keys.s, PARAMS) == m, "noisy bootstrap input does not decrypt"
        assert lwe_decrypt(out, keys.s, PARAMS) == fm, f"Python bootstrap of m = {m} failed"
        bs_cases.append((m, f_idx, fm, ct, out))

    # Chain: bootstrap a noisy m = 1 again and again with f = identity
    a, b = lwe_encrypt(1, keys.s, PARAMS)
    chain = [(a, (b + BS_CHAIN_NOISE) % q)]
    for _ in range(BS_CHAIN):
        chain.append(programmable_bootstrap(chain[-1], BS_F[0], keys, PARAMS))
        assert lwe_decrypt(chain[-1], keys.s, PARAMS) == 1, "Python bootstrap chain failed"

    write_values("bs_v", [x for v in bs_v for x in v], q, seed,
                 "test polynomials, f = identity then NOT, line f*N + j")
    write_values("bs_m", [m for m, _, _, _, _ in bs_cases], PARAMS.p, seed,
                 f"message of each of {len(BS_CASES)} bootstrap inputs")
    write_values("bs_f", [f for _, f, _, _, _ in bs_cases], len(BS_F), seed,
                 "the function of each bootstrap: 0 = identity, 1 = NOT")
    write_values("bs_fm", [fm for _, _, fm, _, _ in bs_cases], PARAMS.p, seed,
                 "f(m), the message of each bootstrap output")
    write_values("bs_in_a", [x for _, _, _, (a, _), _ in bs_cases for x in a], q, seed,
                 f"bootstrap input masks under lwe_s, line c*{PARAMS.n} + i")
    write_values("bs_in_b", [b for _, _, _, (_, b), _ in bs_cases], q, seed,
                 "bootstrap input bodies (extra noise included), one per input")
    write_values("bs_out_a", [x for _, _, _, _, (a, _) in bs_cases for x in a], q, seed,
                 f"programmable_bootstrap(input c) masks, line c*{PARAMS.n} + i")
    write_values("bs_out_b", [b for _, _, _, _, (_, b) in bs_cases], q, seed,
                 "programmable_bootstrap(input c) bodies, one per input")
    write_values("bs_ch_in_a", chain[0][0], q, seed,
                 "bootstrap chain input (noisy m = 1) mask, line i")
    write_values("bs_ch_in_b", [chain[0][1]], q, seed, "bootstrap chain input body")
    write_values("bs_ch_out_a", [x for a, _ in chain[1:] for x in a], q, seed,
                 f"bootstrap chain (f = identity): {BS_CHAIN} outputs, link t at "
                 f"line (t-1)*{PARAMS.n} + i")
    write_values("bs_ch_out_b", [b for _, b in chain[1:]], q, seed,
                 "bootstrap chain output bodies, link t at line t-1")

    print(f"seed {seed}: the TINY keys, {len(BS_CASES)} bootstraps and a chain of "
          f"{BS_CHAIN} -> {INPUT_DIR}, {GOLDEN_DIR}")


if __name__ == "__main__":
    main()

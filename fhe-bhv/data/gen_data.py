# ------------------------------------------------------------
# Write keys, noise and a test case for the hardware
# ------------------------------------------------------------
#
#     python data/gen_data.py     # from fhe-bhv/; Python seed = params.SEED
#     python data/gen_data.py 7   # this seed
#
# Python does all the random work (keygen and the encryption noise), so
# the hardware needs no keygen or sampler. Uses the golden model in
# ../../fhe-golden and writes the .hex files in two folders next to this
# script:
#
#   data/input/   what the hardware reads: keys, noise and messages
#     pk_b.hex, pk_a.hex   public key (b, a)
#     sk.hex               secret key s, for decrypt
#     u.hex                binary ephemeral polynomial
#     e1.hex, e2.hex       small errors, already reduced mod q
#     message.hex          a plaintext m (bits)
#     u_2, e1_2, e2_2      a second encryption's noise, same key
#     message_2.hex        its plaintext
#
#   data/golden/  Python's results, which the hardware must match
#     c0.hex, c1.hex       the ciphertext of message
#     c0_2, c1_2           the ciphertext of message_2
#     add_c0, add_c1       their homomorphic sum, (c0 + c0_2, c1 + c1_2)
#     add_fail_level.hex   first level L at which L copies of (c0, c1)
#                          added together decrypt wrong (one value;
#                          experiments.run_addition_test)
#
# Only the files the testbenches read are written (tb_top_level,
# tb_add_until_fail); the decryptions below are checks in Python only.
#
# The second ciphertext's randomness is drawn after the first's, so
# for a given seed the first ciphertext's files do not change.
#
# Format: one coefficient per line, coefficient 0 first, in hex. One
# coefficient per line (not a whole polynomial) so the same files can
# fill a block RAM later, when N grows.

import random
import sys
from pathlib import Path

OUT = Path(__file__).resolve().parent                       # fhe-bhv/data
INPUT_DIR = OUT / "input"                                   # read by the hardware
GOLDEN_DIR = OUT / "golden"                                 # Python's results
INPUTS = {"pk_b", "pk_a", "sk", "u", "e1", "e2", "message", "u_2", "e1_2", "e2_2", "message_2"}
FHE_GOLDEN = OUT.parent.parent / "fhe-golden"               # the golden model

sys.path.insert(0, str(FHE_GOLDEN))

from params import N, q, SEED                               # noqa: E402
from sampling import sample_binary, sample_small            # noqa: E402
from scheme import keygen, encrypt, decrypt                 # noqa: E402
from operations import ciphertext_add                       # noqa: E402

COEFF_W = (q - 1).bit_length()      # same as $clog2(Q) in fhe_pkg.sv
DIGITS = (COEFF_W + 3) // 4


def write_poly(name, poly, seed):

    assert len(poly) == N

    folder = INPUT_DIR if name in INPUTS else GOLDEN_DIR

    with open(folder / f"{name}.hex", "w", newline="\n") as f:

        f.write(f"// {name}: N={N} q={q} seed={seed}, written by fhe-bhv/data/gen_data.py\n")

        for x in poly:

            assert 0 <= x < q, f"{name}: {x} not in [0, q)"

            f.write(f"{x:0{DIGITS}x}\n")


def write_value(name, value, seed, comment):

    with open(GOLDEN_DIR / f"{name}.hex", "w", newline="\n") as f:

        f.write(f"// {name}: {comment}, seed={seed}, written by fhe-bhv/data/gen_data.py\n")

        f.write(f"{value:08x}\n")


# Same cap as MAX_LEVELS in tb/bfv/tb_add_until_fail.sv
MAX_ADD_LEVELS = 100000


def add_until_fail(ciphertext, message, secret_key):
    """
    The repeated-addition experiment (experiments.run_addition_test),
    without the printing: level L holds L copies of the ciphertext
    added together, which should decrypt to L * m mod t.

    Returns the first level that decrypts wrong, or 0 if none does
    within MAX_ADD_LEVELS.
    """

    current = ciphertext

    for level in range(1, MAX_ADD_LEVELS + 1):

        decrypted, _ = decrypt(current, secret_key)

        expected = [(level * m) % 2 for m in message]

        if decrypted != expected:
            return level

        current = ciphertext_add(current, ciphertext)

    return 0


def main():

    seed = int(sys.argv[1], 0) if len(sys.argv) > 1 else SEED

    random.seed(seed)

    # Keys
    public_key, secret_key = keygen()
    pk_b, pk_a = public_key

    # Encryption noise
    u = sample_binary()
    e1 = [x % q for x in sample_small()]
    e2 = [x % q for x in sample_small()]

    # One test case
    message = [random.randrange(2) for _ in range(N)]
    c0, c1 = encrypt(message, public_key, u, e1, e2)

    decrypted, _ = decrypt((c0, c1), secret_key)
    assert decrypted == message, "Python round trip failed: noise too big?"

    # Second test case: same key, fresh noise
    u_2 = sample_binary()
    e1_2 = [x % q for x in sample_small()]
    e2_2 = [x % q for x in sample_small()]

    message_2 = [random.randrange(2) for _ in range(N)]
    c0_2, c1_2 = encrypt(message_2, public_key, u_2, e1_2, e2_2)

    decrypted_2, _ = decrypt((c0_2, c1_2), secret_key)
    assert decrypted_2 == message_2, "Python round trip failed: noise too big?"

    # Homomorphic sum
    add_c0, add_c1 = ciphertext_add((c0, c1), (c0_2, c1_2))

    add_message = [(x + y) % 2 for x, y in zip(message, message_2)]

    decrypted_add, _ = decrypt((add_c0, add_c1), secret_key)
    assert decrypted_add == add_message, "Python ct_add failed: noise too big?"

    INPUT_DIR.mkdir(exist_ok=True)
    GOLDEN_DIR.mkdir(exist_ok=True)

    for name, poly in [("pk_b", pk_b), ("pk_a", pk_a), ("sk", secret_key),
                       ("u", u), ("e1", e1), ("e2", e2),
                       ("message", message), ("c0", c0), ("c1", c1),
                       ("u_2", u_2), ("e1_2", e1_2), ("e2_2", e2_2),
                       ("message_2", message_2),
                       ("c0_2", c0_2), ("c1_2", c1_2),
                       ("add_c0", add_c0), ("add_c1", add_c1)]:

        write_poly(name, poly, seed)

    fail_level = add_until_fail((c0, c1), message, secret_key)

    write_value("add_fail_level", fail_level, seed,
                f"first level of repeated ct_add of (c0, c1) that decrypts wrong, "
                f"0 = none within {MAX_ADD_LEVELS}")

    print(f"repeated addition of (c0, c1) first fails at level {fail_level}")
    print(f"seed {seed}: keys, noise and test case -> {INPUT_DIR}, {GOLDEN_DIR}")


if __name__ == "__main__":
    main()

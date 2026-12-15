# ------------------------------------------------------------
# Parameters
# ------------------------------------------------------------
#
# Two parameter sets:
#
#   TINY  n = 8,   N = 16,   q = 2^16   small enough to check by hand
#   REAL  n = 630, N = 1024, q = 2^32   the classic TFHE gate-bootstrapping
#                                       set (TFHE library, "128-bit" default)
#
# The modulus q is a power of two, as in TFHE: reduction mod q is free
# (drop the high bits), and gadget decomposition is bit slicing.
#
# Noise widths are given in units of q (integers), not as fractions of the
# torus. A torus width of 2^-15 with q = 2^32 is 2^17 here.
#
# REAL matches the original TFHE parameters. Today's lattice estimator puts
# them somewhat below 128 bits; they are here for size and noise
# behaviour, not as a security claim. TINY is of course not secure at all.

SEED = 1        # Random seed, fixed for reproducible runs


class Params:

    def __init__(self, name, n, N, k, log_q, p,
                 sigma_lwe, sigma_glwe,
                 pbs_base_log, pbs_level,
                 ks_base_log, ks_level):

        self.name = name

        self.n = n                  # LWE dimension (input / output of bootstrap)
        self.N = N                  # GLWE ring degree: Z_q[X] / (X^N + 1)
        self.k = k                  # GLWE dimension (number of mask polynomials)

        self.log_q = log_q
        self.q = 1 << log_q         # Ciphertext modulus, for LWE and GLWE

        self.p = p                  # Plaintext modulus (message space Z_p)

        # One bit of padding on top of the message: m in [0, p) is encoded
        # in the lower half of Z_q, so the phase never wraps past q/2 and
        # the blind rotation never sees the negacyclic sign flip.
        self.Delta = self.q // (2 * p)

        self.sigma_lwe = sigma_lwe      # LWE noise (fresh ct, key switching key)
        self.sigma_glwe = sigma_glwe    # GLWE noise (bootstrapping key)

        # Gadget decomposition for the bootstrapping key (external product)
        self.pbs_base_log = pbs_base_log
        self.pbs_level = pbs_level

        # Gadget decomposition for the key switching key
        self.ks_base_log = ks_base_log
        self.ks_level = ks_level

        # Each of the p messages owns a box of N/p coefficients of the
        # test polynomial. The box must have an even size so the
        # half-box offset used for rounding is an integer.
        assert N % (2 * p) == 0
        self.box = N // p

        assert pbs_base_log * pbs_level <= log_q
        assert ks_base_log * ks_level <= log_q

        # Byte width of one coefficient slot when multiplying polynomials
        # by packing them into big integers (see poly.py). A product of
        # two coefficients is < q^2, a negacyclic product sums N of them,
        # and the external product sums up to (k+1)*level of those. The
        # 8 spare bits cover up to 256 summed products.
        bits = 2 * log_q + N.bit_length() + 8
        self.slot_bytes = (bits + 7) // 8

        # Narrower slots for the external product, where one factor is a
        # signed digit, |d| <= B/2. A slot then holds a sum of
        # (k+1) * level * N products, each below q * B/2 in magnitude,
        # plus a sign bit.
        terms = (k + 1) * pbs_level * N
        bits = log_q + (pbs_base_log - 1) + terms.bit_length() + 1
        self.ext_slot_bytes = (bits + 7) // 8

    def noiseless(self):
        """
        The same parameters with all noise switched off. Useful with TINY:
        then every intermediate value can be predicted exactly.
        """

        return Params(self.name + " (noiseless)", self.n, self.N, self.k,
                      self.log_q, self.p, 0, 0,
                      self.pbs_base_log, self.pbs_level,
                      self.ks_base_log, self.ks_level)

    def __str__(self):

        return (f"{self.name}: n = {self.n}, N = {self.N}, k = {self.k}, "
                f"q = 2^{self.log_q}, p = {self.p}, Delta = 2^{self.Delta.bit_length() - 1}, "
                f"sigma_lwe = {self.sigma_lwe}, sigma_glwe = {self.sigma_glwe}, "
                f"PBS B = 2^{self.pbs_base_log} x {self.pbs_level}, "
                f"KS B = 2^{self.ks_base_log} x {self.ks_level}")


# Tiny: both decompositions cover all 16 bits (4 x 4), so they are exact.
# With noiseless() the only approximation left in the whole bootstrap is
# the modulus switch, and every other value can be checked by hand.
#
# p = 2: with n = 8 the modulus switch noise has a std of about 0.65 in
# units of 2N, so a half box of N/(2p) = 4 gives a wide margin. (p = 4
# would leave a half box of 2, roughly 3 sigma.)
TINY = Params(
    name="tiny",
    n=8,
    N=16,
    k=1,
    log_q=16,
    p=2,
    sigma_lwe=1.0,
    sigma_glwe=1.0,
    pbs_base_log=4,
    pbs_level=4,
    ks_base_log=4,
    ks_level=4,
)

# Real: TFHE library default gate-bootstrapping parameters.
#   LWE noise  2^-15 -> 2^17 in units of q = 2^32
#   GLWE noise 2^-25 -> 2^7
# p = 4 (2-bit messages), enough to evaluate any 2-input boolean gate
# as one bootstrap of x + y.
REAL = Params(
    name="real",
    n=630,
    N=1024,
    k=1,
    log_q=32,
    p=4,
    sigma_lwe=2.0 ** 17,
    sigma_glwe=2.0 ** 7,
    pbs_base_log=7,
    pbs_level=3,
    ks_base_log=2,
    ks_level=8,
)

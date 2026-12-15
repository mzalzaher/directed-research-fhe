from arith import round_div, centered, decompose, gadget
from sampling import sample_uniform, sample_binary, sample_gaussian


# ------------------------------------------------------------
# LWE
# ------------------------------------------------------------
#
# Secret key: s in {0,1}^n.
# Ciphertext: (a, b), a in Z_q^n, b in Z_q, with
#
#     b = <a, s> + Delta * m + e        (mod q)
#
# The phase b - <a, s> = Delta * m + e. Decryption rounds the phase to
# the nearest multiple of Delta.


def lwe_keygen(n):

    return sample_binary(n)


def encode(m, params):
    """
    Delta * m. m is taken mod 2p: values in [0, p) keep the padding bit
    clear; sums of a few messages (as in x + y for a gate) may still fit.
    """

    return (m % (2 * params.p)) * params.Delta


def decode(phase, params):
    """
    round(phase / Delta) mod 2p. A value >= p means the padding bit is set.
    """

    return round_div(phase, params.Delta) % (2 * params.p)


def lwe_encrypt_raw(mu, s, params, sigma):
    """
    Encrypt an already encoded value mu in Z_q under s.
    """

    q = params.q

    a = sample_uniform(len(s), params.log_q)
    e = sample_gaussian(1, sigma, q)[0]

    b = (sum(x * y for x, y in zip(a, s)) + mu + e) % q

    return (a, b)


def lwe_encrypt(m, s, params):

    return lwe_encrypt_raw(encode(m, params), s, params, params.sigma_lwe)


def lwe_phase(ct, s, q):
    """
    b - <a, s> mod q.
    """

    a, b = ct

    return (b - sum(x * y for x, y in zip(a, s))) % q


def lwe_decrypt(ct, s, params):

    return decode(lwe_phase(ct, s, params.q), params)


def lwe_noise(ct, s, m, params):
    """
    Signed error of ct, assuming it encrypts m: phase - Delta * m, centered.
    """

    return centered(lwe_phase(ct, s, params.q) - encode(m, params), params.q)


def lwe_trivial(mu, n):
    """
    Noiseless "encryption" with a = 0. Anyone can make one.
    """

    return ([0] * n, mu)


def lwe_add(x, y, q):

    a = [(u + v) % q for u, v in zip(x[0], y[0])]

    return (a, (x[1] + y[1]) % q)


def lwe_sub(x, y, q):

    a = [(u - v) % q for u, v in zip(x[0], y[0])]

    return (a, (x[1] - y[1]) % q)


# ------------------------------------------------------------
# Key Switching
# ------------------------------------------------------------
#
# Turns an LWE ciphertext under s_in (dimension n_in) into one under s_out
# (dimension n_out), same message.
#
# Key switching key: for each input key bit j and level l,
#
#     KSK[j][l] = LWE_{s_out}( s_in[j] * g_l )
#
# To switch (a, b): decompose every a_j into digits d_{j,l}, then
#
#     out = (0, b) - sum_{j,l} d_{j,l} * KSK[j][l]
#
# Phase of out:
#
#     b - sum_{j,l} d_{j,l} * s_in[j] * g_l  ~=  b - sum_j a_j * s_in[j]
#
# which is the phase of the input, plus the KSK noise times the digits,
# plus the decomposition rounding error times s_in.


def ks_keygen(s_in, s_out, params):

    ksk = []

    for s_j in s_in:

        row = []

        for l in range(params.ks_level):

            mu = s_j * gadget(params.log_q, params.ks_base_log, l)

            row.append(lwe_encrypt_raw(mu, s_out, params, params.sigma_lwe))

        ksk.append(row)

    return ksk


def keyswitch(ct, ksk, params):

    q = params.q

    a_in, b_in = ct

    n_out = len(ksk[0][0][0])

    a = [0] * n_out
    b = b_in

    for j, a_j in enumerate(a_in):

        digits = decompose(a_j, params.log_q, params.ks_base_log, params.ks_level)

        for l, d in enumerate(digits):

            if d == 0:
                continue

            k_a, k_b = ksk[j][l]

            a = [x - d * y for x, y in zip(a, k_a)]
            b -= d * k_b

    a = [x % q for x in a]
    b %= q

    return (a, b)

from arith import decompose, gadget, round_div
from poly import (poly_zero, poly_add, poly_sub, monomial_mul, poly_mul,
                  pack, pack_signed, unpack_signed_negacyclic)
from sampling import sample_uniform, sample_binary, sample_gaussian


# ------------------------------------------------------------
# GLWE
# ------------------------------------------------------------
#
# Ring R_q = Z_q[X] / (X^N + 1).
#
# Secret key: S = (S_0, .., S_{k-1}), binary polynomials.
# Ciphertext: (A, B), A = (A_0, .., A_{k-1}) in R_q^k, B in R_q, with
#
#     B = sum_i A_i * S_i + M + E
#
# Phase: B - sum_i A_i * S_i = M + E. With k = 1 this is RLWE.


def glwe_keygen(params):

    return [sample_binary(params.N) for _ in range(params.k)]


def glwe_encrypt(M, S, params):
    """
    Encrypt the polynomial M (already encoded, coefficients in Z_q).
    """

    q = params.q

    A = [sample_uniform(params.N, params.log_q) for _ in range(params.k)]
    E = sample_gaussian(params.N, params.sigma_glwe, q)

    B = poly_add(M, E, q)

    for A_i, S_i in zip(A, S):

        B = poly_add(B, poly_mul(A_i, S_i, q, params.slot_bytes), q)

    return (A, B)


def glwe_phase(ct, S, params):

    q = params.q

    A, B = ct

    phase = B

    for A_i, S_i in zip(A, S):

        phase = poly_sub(phase, poly_mul(A_i, S_i, q, params.slot_bytes), q)

    return phase


def glwe_decrypt(ct, S, params):
    """
    Decode every coefficient of the phase: round(phase_i / Delta) mod 2p.
    """

    return [round_div(x, params.Delta) % (2 * params.p) for x in glwe_phase(ct, S, params)]


def glwe_trivial(M, params):
    """
    (0, M): a noiseless encryption of M under any key.
    """

    return ([poly_zero(params.N) for _ in range(params.k)], list(M))


def glwe_add(x, y, q):

    A = [poly_add(u, v, q) for u, v in zip(x[0], y[0])]

    return (A, poly_add(x[1], y[1], q))


def glwe_sub(x, y, q):

    A = [poly_sub(u, v, q) for u, v in zip(x[0], y[0])]

    return (A, poly_sub(x[1], y[1], q))


def glwe_rotate(ct, e, q):
    """
    Multiply every component by X^e. The phase gets multiplied by X^e too.
    """

    A, B = ct

    return ([monomial_mul(A_i, e, q) for A_i in A], monomial_mul(B, e, q))


# ------------------------------------------------------------
# GGSW and the external product
# ------------------------------------------------------------
#
# A GGSW encryption of a small integer mu is a list of (k+1) * level GLWE
# ciphertexts ("rows"). Row r = c * level + l, for component c in 0..k and
# level l, is an encryption of zero with mu * g_l added to component c:
#
#     c < k:  (A + mu*g_l in A_c, B)   phase  = E - mu * g_l * S_c
#     c = k:  (A, B + mu*g_l)          phase  = E + mu * g_l
#
# External product GGSW(mu) [x] GLWE(M):
#   decompose every coefficient of every component of the GLWE into
#   digits, giving (k+1) * level small polynomials D_r, then
#
#       out = sum_r D_r * row_r
#
#   Phase of out = sum_r D_r * phase(row_r)
#                = mu * (B - sum_c A_c * S_c) + small
#                = mu * M + small
#
# The "small" is the row noise times the small digits, plus the
# decomposition rounding error times mu * S. Unlike a GLWE x GLWE
# product, the noise of the GLWE input is not multiplied up: this is
# why the bootstrap's noise does not depend on the input noise.


class GGSW:

    def __init__(self, rows, slot_bytes):

        self.rows = rows

        # Each row's k+1 polynomials, packed once for the fast multiplier
        # (see poly.py)
        self.packed = [[pack(poly, slot_bytes) for poly in (A + [B])]
                       for (A, B) in rows]


def ggsw_encrypt(mu, S, params):

    q = params.q

    rows = []

    for c in range(params.k + 1):

        for l in range(params.pbs_level):

            A, B = glwe_encrypt(poly_zero(params.N), S, params)

            g = gadget(params.log_q, params.pbs_base_log, l)

            # mu * g_l as a constant polynomial, added to component c
            if c < params.k:
                A[c][0] = (A[c][0] + mu * g) % q

            else:
                B[0] = (B[0] + mu * g) % q

            rows.append((A, B))

    return GGSW(rows, params.ext_slot_bytes)


def decompose_poly(poly, params):
    """
    Decompose every coefficient. Returns `level` polynomials of signed
    digits in [-B/2, B/2). Digit polynomial l goes with gadget value g_l.
    """

    levels = params.pbs_level

    digit_polys = [[0] * params.N for _ in range(levels)]

    for i, x in enumerate(poly):

        digits = decompose(x, params.log_q, params.pbs_base_log, levels)

        for l in range(levels):

            digit_polys[l][i] = digits[l]

    return digit_polys


def external_product(ggsw, ct, params):

    q = params.q
    N = params.N
    sb = params.ext_slot_bytes

    A, B = ct

    # D_r, in row order r = c * level + l
    digits = []

    for poly in A + [B]:

        digits.extend(decompose_poly(poly, params))

    packed_digits = [pack_signed(D, sb) for D in digits]

    # For each output component t: sum_r D_r * row_r[t], unpacked once
    out = []

    for t in range(params.k + 1):

        total = 0

        for r, D in enumerate(packed_digits):

            total += D * ggsw.packed[r][t]

        out.append(unpack_signed_negacyclic(total, N, sb, q))

    return (out[:params.k], out[params.k])


def cmux(ggsw_bit, ct0, ct1, params):
    """
    Homomorphic "if bit then ct1 else ct0":

        ct0 + GGSW(bit) [x] (ct1 - ct0)
    """

    q = params.q

    diff = glwe_sub(ct1, ct0, q)

    return glwe_add(ct0, external_product(ggsw_bit, diff, params), q)


# ------------------------------------------------------------
# Sample Extraction
# ------------------------------------------------------------
#
# Turns a GLWE encryption of M(X) into an LWE encryption of its constant
# coefficient M_0, under the "extracted" key: all k*N coefficients of S
# in a row. No noise is added.
#
# Constant coefficient of A_i * S_i (negacyclic):
#
#     A_i[0] * S_i[0]  -  sum_{j=1}^{N-1} A_i[N-j] * S_i[j]
#
# so the LWE mask for key bit S_i[j] is A_i[0] for j = 0 and -A_i[N-j]
# for j >= 1, and b = B[0].


def extracted_key(S):

    s = []

    for S_i in S:

        s.extend(S_i)

    return s


def sample_extract(ct, params):

    q = params.q
    N = params.N

    A, B = ct

    a = []

    for A_i in A:

        a.append(A_i[0])

        for j in range(1, N):

            a.append((-A_i[N - j]) % q)

    return (a, B[0])

from params import N, q, t
from poly import poly_add, poly_mul_raw, center_poly, round_div
from relin import relinearize


# ------------------------------------------------------------
# Homomorphic Addition
# ------------------------------------------------------------

def ciphertext_add(ct1, ct2):
    """
    Add two ciphertexts component-wise.

        (c0, c1) + (d0, d1)

            =

        (c0+d0, c1+d1)
    """

    c0, c1 = ct1
    d0, d1 = ct2

    return (poly_add(c0, d0, q), poly_add(c1, d1, q))


# ------------------------------------------------------------
# Scaling After Multiplication
# ------------------------------------------------------------

def scale_raw_poly(poly):
    """
    Multiplication creates approximately:

        Delta^2 * m1*m2

    We want:

        Delta * m1*m2

    so scale the raw product by:

        t/q

    BEFORE reducing modulo q.

    Integer rounding (round_div): x can be far larger than a
    float holds exactly once N and q grow.
    """

    result = []

    for x in poly:

        value = round_div(t * x, q) % q

        result.append(value)

    return result


# ------------------------------------------------------------
# Homomorphic Multiplication
# ------------------------------------------------------------

def ciphertext_mul(ct1, ct2, relin_keys):
    """
    Multiply two ciphertexts.

        ct1 = (c0, c1)
        ct2 = (d0, d1)

    Raw multiplication:

        r0 = c0*d0

        r1 = c0*d1 + c1*d0

        r2 = c1*d1

    producing:

        r0 + r1*s + r2*s^2

    Then:

        centering
            ->
        raw multiplication
            ->
        scaling
            ->
        modulo q
            ->
        relinearization

    The ciphertext coefficients are first moved from [0, q) to
    (-q/2, q/2], as in the FV paper. Multiplying the [0, q) values
    directly still decrypts, but the noise grows much faster.
    """

    # Centered: coefficients in (-q/2, q/2] instead of [0, q)
    c0 = center_poly(ct1[0])
    c1 = center_poly(ct1[1])
    d0 = center_poly(ct2[0])
    d1 = center_poly(ct2[1])

    # --------------------------------------------------------
    # r0
    # --------------------------------------------------------

    r0_raw = poly_mul_raw(c0, d0)

    # --------------------------------------------------------
    # r1
    # --------------------------------------------------------

    c0d1_raw = poly_mul_raw(c0, d1)

    c1d0_raw = poly_mul_raw(c1, d0)

    r1_raw = []

    for i in range(N):

        value = c0d1_raw[i] + c1d0_raw[i]

        r1_raw.append(value)

    # --------------------------------------------------------
    # r2
    # --------------------------------------------------------

    r2_raw = poly_mul_raw(c1, d1)

    # --------------------------------------------------------
    # Scale before modulo q
    # --------------------------------------------------------

    r0 = scale_raw_poly(r0_raw)

    r1 = scale_raw_poly(r1_raw)

    r2 = scale_raw_poly(r2_raw)

    # --------------------------------------------------------
    # Relinearize
    # --------------------------------------------------------

    return relinearize(r0, r1, r2, relin_keys)

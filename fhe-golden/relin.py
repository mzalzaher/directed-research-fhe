import math

from params import N, q, BASE
from poly import poly_add, poly_mul
from sampling import sample_small, sample_uniform


# ------------------------------------------------------------
# Relinearization Key Generation
# ------------------------------------------------------------

def relin_keygen(secret_key):
    """
    Generate evaluation keys used to replace
    the s^2 term created during multiplication.
    """

    s = secret_key

    # s^2
    s_squared = poly_mul(s, s, q)

    # Number of base-BASE digits required
    levels = math.ceil(math.log(q, BASE))

    relin_keys = []

    for i in range(levels):

        # Random polynomial
        a = sample_uniform()

        # Fresh error
        e = sample_small()

        # BASE^i * s^2
        target = []

        for j in range(N):

            value = ((BASE ** i) * s_squared[j]) % q

            target.append(value)

        # a*s
        a_times_s = poly_mul(a, s, q)

        # b = -a*s - e + BASE^i*s^2
        b = []

        for j in range(N):

            value = (-a_times_s[j] - e[j] + target[j]) % q

            b.append(value)

        relin_keys.append((b, a))

    return relin_keys


# ------------------------------------------------------------
# Base Decomposition
# ------------------------------------------------------------

def decompose_poly(poly):
    """
    Decompose every coefficient into base-BASE digits.
    """

    levels = math.ceil(math.log(q, BASE))

    digits = []


    # build empty grid 
    for _ in range(levels):

        value = [0] * N

        digits.append(value)

    # j = which coefficient of r2 (x^0 ... x^(N-1))
    for j in range(N):

        value = poly[j] % q

        # i = digit position, worth BASE^i
        for i in range(levels):

            digits[i][j] = value % BASE

            value = value // BASE # throw away remainder

    return digits


# ------------------------------------------------------------
# Relinearization
# ------------------------------------------------------------

def relinearize(c0, c1, c2, relin_keys):
    """
    Convert:

        (c0, c1, c2)

    back into:

        (c0', c1')

    so decryption returns to:

        c0' + c1'*s
    """

    digits = decompose_poly(c2)

    new_c0 = c0[:]
    new_c1 = c1[:]

    for i in range(len(relin_keys)):

        b_i, a_i = relin_keys[i]

        term0 = poly_mul(digits[i], b_i, q)

        term1 = poly_mul(digits[i], a_i, q)

        new_c0 = poly_add(new_c0, term0, q)

        new_c1 = poly_add(new_c1, term1, q)

    return (new_c0, new_c1)

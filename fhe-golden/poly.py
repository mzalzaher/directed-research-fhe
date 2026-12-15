from params import N, q


# ------------------------------------------------------------
# Polynomial Arithmetic
# ------------------------------------------------------------

def poly_add(a, b, modulus):
    """
    Add two polynomials coefficient-wise modulo modulus.

    c_i = (a_i + b_i) mod modulus
    """

    result = []

    for i in range(N):

        value = (a[i] + b[i]) % modulus

        result.append(value)

    return result


def poly_mul(a, b, modulus):
    """
    Multiply two polynomials in:

        Z_modulus[x] / (x^N + 1)

    Since:
        x^N = -1

    any term x^(N+k) becomes -x^k.

    Coefficients are reduced modulo modulus.
    """

    result = [0] * N

    for i in range(N):
        for j in range(N):

            degree = i + j
            coefficient = a[i] * b[j]

            if degree < N:
                result[degree] += coefficient

            else:
                result[degree - N] -= coefficient

    reduced = []

    for x in result:

        value = x % modulus

        reduced.append(value)

    return reduced


def poly_mul_raw(a, b):
    """
    Multiply two polynomials in:

        Z[x] / (x^N + 1)

    WITHOUT reducing coefficients modulo q.

    Needed during ciphertext multiplication so scaling
    happens before coefficient reduction.
    """

    result = [0] * N

    for i in range(N):
        for j in range(N):

            degree = i + j
            coefficient = a[i] * b[j]

            if degree < N:
                result[degree] += coefficient

            else:
                result[degree - N] -= coefficient

    return result


def centered_mod(x, modulus):
    """
    Represent a value modulo modulus using the
    equivalent signed value closest to zero.

    Example with q = 257:

        256 -> -1
        255 -> -2
        1   ->  1
    """

    x %= modulus

    if x > modulus // 2:
        x -= modulus

    return x


def center_poly(poly):
    """
    Apply centered_mod to every coefficient, with modulus q:

        [0, q)  ->  (-q/2, q/2]

    Used before ciphertext multiplication, so the raw product
    is computed on the small signed representatives.
    """

    result = []

    for x in poly:

        value = centered_mod(x, q)

        result.append(value)

    return result


def round_div(a, b):
    """
    round(a / b) for integers, b > 0, without floats.

    Rounds halves up (towards +infinity), as hardware does:

        floor((2a + b) / 2b)

    Works for negative a too: // in Python floors.
    """

    return (2 * a + b) // (2 * b)

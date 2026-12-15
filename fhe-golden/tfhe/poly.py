# ------------------------------------------------------------
# Polynomial Arithmetic in Z_q[X] / (X^N + 1)
# ------------------------------------------------------------
#
# A polynomial is a list of N coefficients in [0, q), lowest degree first.
# N is taken from the length of the list.


def poly_zero(N):

    return [0] * N


def poly_add(a, b, q):
    """
    c_i = (a_i + b_i) mod q
    """

    return [(x + y) % q for x, y in zip(a, b)]


def poly_sub(a, b, q):
    """
    c_i = (a_i - b_i) mod q
    """

    return [(x - y) % q for x, y in zip(a, b)]


def monomial_mul(poly, e, q):
    """
    Multiply by X^e, e taken mod 2N.

    Since X^N = -1, X has order 2N, and multiplying by X^e is a
    negacyclic rotation:

        0 <= e < N:   coefficient i moves to i + e; the top e
                      coefficients wrap around to the bottom, negated
        N <= e < 2N:  X^e = -X^(e - N): rotate by e - N, then negate

    This is the only "multiplication" in the blind rotation loop besides
    the external product: no hardware multiplier needed, just a shifter
    and a conditional negation.
    """

    N = len(poly)
    e %= 2 * N

    negate_all = e >= N

    if negate_all:
        e -= N

    # Bottom e coefficients: the wrapped (negated) top of the input
    wrapped = [(-c) % q for c in poly[N - e:]]

    # Remaining coefficients: shifted up by e
    shifted = poly[:N - e]

    result = wrapped + shifted

    if negate_all:
        result = [(-c) % q for c in result]

    return result


def poly_mul_schoolbook(a, b, q):
    """
    Negacyclic product a * b mod (X^N + 1, q), the obvious way:

        x^(i+j) with i + j >= N becomes -x^(i+j-N)

    O(N^2). The reference for poly_mul; fine for N = 16, slow for 1024.
    """

    N = len(a)

    result = [0] * N

    for i in range(N):
        for j in range(N):

            degree = i + j
            coefficient = a[i] * b[j]

            if degree < N:
                result[degree] += coefficient

            else:
                result[degree - N] -= coefficient

    return [x % q for x in result]


# ------------------------------------------------------------
# Fast multiplication by packing (Kronecker substitution)
# ------------------------------------------------------------
#
# Pure Python schoolbook at N = 1024 takes about a second per product, and
# one bootstrap needs thousands. Instead each polynomial is packed into one
# big integer, one coefficient per fixed-width slot:
#
#     A = sum_i a_i * 2^(w*i)
#
# Then the integer product A * B holds the plain (not reduced) polynomial
# product, one coefficient per slot, as long as w is wide enough that no
# slot overflows. Python multiplies big integers with Karatsuba, so this
# is exact and fast. The negacyclic reduction is done when unpacking:
#
#     c_i = slot_i - slot_(i+N)   (mod q)
#
# This is only a software speed trick for the golden model. Hardware
# would use an FFT or NTT; the results are identical because everything
# here is exact.
#
# Sums of products can stay packed: sum_r A_r * B_r is unpacked once
# (used by the external product), provided the slot width allows it
# (see Params.slot_bytes).


def pack(poly, slot_bytes):
    """
    Pack coefficients in [0, q) into one integer, slot_bytes per slot.
    """

    data = b"".join(c.to_bytes(slot_bytes, "little") for c in poly)

    return int.from_bytes(data, "little")


def unpack_negacyclic(value, N, slot_bytes, q):
    """
    Unpack a packed product (2N slots) and reduce mod (X^N + 1, q).
    """

    raw = value.to_bytes(2 * N * slot_bytes, "little")

    slots = [int.from_bytes(raw[i * slot_bytes:(i + 1) * slot_bytes], "little")
             for i in range(2 * N)]

    return [(slots[i] - slots[i + N]) % q for i in range(N)]


_ONES = {}


def _ones(count, slot_bytes):
    """
    pack([1] * count): adding bias * this adds bias to every slot.
    """

    key = (count, slot_bytes)

    if key not in _ONES:
        _ONES[key] = pack([1] * count, slot_bytes)

    return _ONES[key]


def pack_signed(values, slot_bytes):
    """
    Pack small signed values. The integer sum_i v_i * 2^(w*i) is still
    well defined with negative v_i; it is built by biasing every value
    to be non-negative, packing, then subtracting the bias again.
    """

    bias = 1 << (8 * slot_bytes - 1)

    biased = pack([v + bias for v in values], slot_bytes)

    return biased - bias * _ones(len(values), slot_bytes)


def unpack_signed_negacyclic(value, N, slot_bytes, q):
    """
    Unpack a packed product whose slots are signed, each in
    (-2^(w-1), 2^(w-1)), and reduce mod (X^N + 1, q).

    Adding 2^(w-1) to every slot makes them all non-negative, so they
    can be read off independently.
    """

    bias = 1 << (8 * slot_bytes - 1)

    raw = (value + bias * _ones(2 * N, slot_bytes)).to_bytes(2 * N * slot_bytes, "little")

    slots = [int.from_bytes(raw[i * slot_bytes:(i + 1) * slot_bytes], "little") - bias
             for i in range(2 * N)]

    return [(slots[i] - slots[i + N]) % q for i in range(N)]


def poly_mul(a, b, q, slot_bytes):
    """
    Negacyclic product a * b mod (X^N + 1, q). Same result as
    poly_mul_schoolbook. Coefficients must be in [0, q).
    """

    N = len(a)

    product = pack(a, slot_bytes) * pack(b, slot_bytes)

    return unpack_negacyclic(product, N, slot_bytes, q)

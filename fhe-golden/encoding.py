from params import q, t, Delta
from poly import round_div


# ------------------------------------------------------------
# Encoding / Decoding
# ------------------------------------------------------------

def encode(message):
    """
    Encode plaintext from modulus t into modulus q.

        m -> Delta * m
    """

    result = []

    for x in message:

        value = (Delta * x) % q

        result.append(value)

    return result


def decode(poly):
    """
    Decode from modulus q back into modulus t.

        m = round((t/q) * v) mod t

    Integer rounding (round_div), no floats.
    """

    result = []

    for x in poly:

        x %= q

        value = round_div(t * x, q) % t

        result.append(value)

    return result

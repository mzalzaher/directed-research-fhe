# ------------------------------------------------------------
# Scalar Arithmetic
# ------------------------------------------------------------
#
# Integer-only helpers: rounding, centering, modulus switching and the
# signed gadget decomposition. No floats anywhere in the scheme, except
# when sampling Gaussian noise.


def round_div(a, b):
    """
    round(a / b) for integers, b > 0, without floats.

    Rounds halves up (towards +infinity), as hardware does:

        floor((2a + b) / 2b)

    Works for negative a too: // in Python floors.
    """

    return (2 * a + b) // (2 * b)


def centered(x, modulus):
    """
    Representative of x mod modulus in (-modulus/2, modulus/2].
    """

    x %= modulus

    if x > modulus // 2:
        x -= modulus

    return x


def mod_switch(x, q, new_q):
    """
    Map x in Z_q to Z_new_q:

        round(x * new_q / q) mod new_q

    In the bootstrap new_q = 2N. With q a power of two this is just
    "keep the top log2(2N) bits, rounded".
    """

    return round_div(x * new_q, q) % new_q


def gadget(log_q, base_log, level):
    """
    Gadget value for decomposition level l (l = 0 is the most significant):

        g_l = q / B^(l+1)  =  2^(log_q - (l+1) * base_log)
    """

    return 1 << (log_q - (level + 1) * base_log)


def decompose(x, log_q, base_log, levels):
    """
    Signed gadget decomposition of x in Z_q, q = 2^log_q.

    Returns digits d_0 .. d_{levels-1}, each in [-B/2, B/2), B = 2^base_log,
    such that

        sum_l d_l * g_l  =  x  (mod q)  up to a rounding error of at most
                                        q / (2 B^levels)

    Steps:
      1. Round x to the closest multiple of q / B^levels and keep the
         top base_log * levels bits as an integer x_r.
      2. Cut x_r into base-B digits, least significant first. A digit
         >= B/2 becomes d - B with a carry of 1 into the next digit.
         The carry out of the top digit is a multiple of q, so it is
         dropped.

    If base_log * levels == log_q the decomposition is exact.
    """

    shift = log_q - base_log * levels

    B = 1 << base_log
    half = B >> 1

    x_r = round_div(x % (1 << log_q), 1 << shift) % (1 << (base_log * levels))

    digits = [0] * levels

    for l in reversed(range(levels)):

        d = x_r & (B - 1)
        x_r >>= base_log

        if d >= half:
            d -= B
            x_r += 1

        digits[l] = d

    return digits


def recompose(digits, log_q, base_log):
    """
    Inverse of decompose: sum_l d_l * g_l mod q.
    """

    total = 0

    for l, d in enumerate(digits):

        total += d * gadget(log_q, base_log, l)

    return total % (1 << log_q)

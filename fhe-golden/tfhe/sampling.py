import random


# ------------------------------------------------------------
# Sampling
# ------------------------------------------------------------


def sample_uniform(count, log_q):
    """
    count values uniform in [0, q), q = 2^log_q.
    """

    return [random.getrandbits(log_q) for _ in range(count)]


def sample_binary(count):
    """
    count values in {0, 1}. TFHE secret keys are binary.
    """

    return [random.getrandbits(1) for _ in range(count)]


def sample_gaussian(count, sigma, q):
    """
    count values from a rounded Gaussian of width sigma, reduced mod q.
    sigma = 0 gives all zeros (noiseless mode).
    """

    if sigma == 0:
        return [0] * count

    return [round(random.gauss(0, sigma)) % q for _ in range(count)]

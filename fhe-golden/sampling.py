import random

from params import N, q, SIGMA


# ------------------------------------------------------------
# Sampling
# ------------------------------------------------------------

def sample_small():
    """
    Sample a small error polynomial.

    Coefficients:
        discrete Gaussian with width SIGMA, as in the paper
        (a rounded continuous Gaussian, close enough for a toy)
    """

    result = []

    for _ in range(N):

        value = round(random.gauss(0, SIGMA))

        result.append(value)

    return result


def sample_binary():
    """
    Sample a binary polynomial.

    Coefficients:
        {0, 1}

    Used for s and u, as in the paper (s, u from R_2).
    """

    result = []

    for _ in range(N):

        value = random.choice([0, 1])

        result.append(value)

    return result


def sample_uniform():
    """
    # Sample a polynomial uniformly modulo q.
    """

    result = []

    for _ in range(N):

        value = random.randrange(q)

        result.append(value)

    return result

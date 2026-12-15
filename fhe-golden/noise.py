from params import N, q
from poly import centered_mod
from encoding import encode


# ------------------------------------------------------------
# Noise Measurement
# ------------------------------------------------------------

def measure_noise(v, expected_message):
    """
    Compare decrypted polynomial v against:

        Delta * expected_message

    and report the centered difference.
    """

    expected = encode(expected_message)

    noise = []

    for i in range(N):

        difference = v[i] - expected[i]

        value = centered_mod(difference, q)

        noise.append(value)

    return noise

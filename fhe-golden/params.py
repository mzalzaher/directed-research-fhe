# ------------------------------------------------------------
# Parameters
# ------------------------------------------------------------

N = 4           # Polynomial ring: Z_q[x] / (x^N + 1), N a power of 2
q = 40961       # Ciphertext modulus: prime, q = 1 (mod 2N) for N <= 4096 (NTT-friendly)
t = 2           # Plaintext modulus

Delta = q // t  # q odd, so Delta = (q - 1) / 2 and q mod t = 1

BASE = 8        # Base used for relinearization

SIGMA = 3.2     # Width of the discrete Gaussian used for errors

SEED = 1        # Random seed, fixed for reproducible runs

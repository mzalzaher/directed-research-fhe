from params import N, q
from poly import poly_add, poly_mul
from sampling import sample_small, sample_binary, sample_uniform
from encoding import encode, decode


# ------------------------------------------------------------
# Key Generation
# ------------------------------------------------------------

def keygen():
    """
    Generate:

        secret key = s
        public key = (b, a)

    where:

        b = -(a*s + e) mod q
    """

    # Binary secret polynomial
    s = sample_binary()

    # Uniform random polynomial
    a = sample_uniform()

    # Small error
    e = sample_small()

    # a*s
    a_times_s = poly_mul(a, s, q)

    # b = -(a*s + e)
    b = []

    for i in range(N):

        value = (-a_times_s[i] - e[i]) % q

        b.append(value)

    public_key = (b, a)
    secret_key = s

    return public_key, secret_key


# ------------------------------------------------------------
# Encryption
# ------------------------------------------------------------

def encrypt(message, public_key, u=None, e1=None, e2=None):
    """
    Encrypt plaintext m.

        c0 = b*u + e1 + Delta*m
        c1 = a*u + e2

    u, e1, e2 are sampled here unless given. Passing them in lets the
    hardware testbench use exactly the same values (see
    fhe-bhv/data/gen_data.py). Given e1, e2 must already be mod q.
    """

    b, a = public_key

    # Binary ephemeral polynomial
    if u is None:

        u = sample_binary()

    # Fresh errors
    if e1 is None:

        e1 = []

        for x in sample_small():

            value = x % q

            e1.append(value)

    if e2 is None:

        e2 = []

        for x in sample_small():

            value = x % q

            e2.append(value)

    # Encode plaintext
    encoded_message = encode(message)

    # --------------------------------------------------------
    # c0 = b*u + e1 + Delta*m
    # --------------------------------------------------------

    bu = poly_mul(b, u, q)

    c0 = poly_add(bu, e1, q)

    c0 = poly_add(c0, encoded_message, q)

    # --------------------------------------------------------
    # c1 = a*u + e2
    # --------------------------------------------------------

    au = poly_mul(a, u, q)

    c1 = poly_add(au, e2, q)

    return (c0, c1)


# ------------------------------------------------------------
# Decryption
# ------------------------------------------------------------

def decrypt(ciphertext, secret_key):
    """
    Decrypt:

        v = c0 + c1*s

    Then decode v.
    """

    c0, c1 = ciphertext
    s = secret_key

    c1_times_s = poly_mul(c1, s, q)

    v = poly_add(c0, c1_times_s, q)

    message = decode(v)

    return message, v

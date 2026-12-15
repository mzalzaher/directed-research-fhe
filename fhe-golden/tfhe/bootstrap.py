from arith import mod_switch
from poly import monomial_mul
from lwe import lwe_keygen, encode, ks_keygen, keyswitch
from glwe import (glwe_keygen, glwe_trivial, glwe_rotate, ggsw_encrypt, cmux,
                  sample_extract, extracted_key)


# ------------------------------------------------------------
# Programmable Bootstrapping (PBS)
# ------------------------------------------------------------
#
# Input:  LWE ciphertext of m under s (dimension n), any noise below Delta/2
# Output: LWE ciphertext of f(m) under s, with fresh, fixed noise
#
# Steps:
#
#   1. Modulus switch    (a, b) mod q  ->  (a~, b~) mod 2N
#                        phase~ = b~ - <a~, s> ~= m * N/p   (mod 2N)
#
#   2. Blind rotation    ACC = X^-(b~ + h) * v(X), then for each i:
#                        ACC = CMux(BSK_i, ACC, X^(a~_i) * ACC)
#                        so ACC ends up as X^-(phase~ + h) * v(X), with
#                        h = N/(2p) a half box, used for rounding.
#
#   3. Sample extract    constant coefficient of ACC = v[phase~ + h]
#                        = Delta * f(m). LWE of dimension k*N.
#
#   4. Key switch        back to s, dimension n.
#
# Test polynomial: v[j] = Delta * f(j // box), box = N/p. Message m owns
# coefficients m*box .. (m+1)*box - 1. Since phase~ ~= m*box, adding h
# puts phase~ + h in the middle of box m, so any modulus-switch noise
# below h still lands in the right box.
#
# The padding bit keeps phase~ + h in [0, N): the negacyclic wrap
# (X^N = -1) would otherwise flip the sign of the result.
#
# Bootstrapping key: BSK_i = GGSW_S(s_i), one per LWE key bit.


class Keys:
    """
    All keys for one parameter set.

    Secret:  s       LWE key, dimension n
             S       GLWE key, k polynomials of degree < N
             s_big   S flattened: the key of extracted ciphertexts
    Public:  bsk     bootstrapping key, n GGSWs
             ksk     key switching key s_big -> s
    """

    def __init__(self, params):

        self.s = lwe_keygen(params.n)
        self.S = glwe_keygen(params)
        self.s_big = extracted_key(self.S)

        self.bsk = [ggsw_encrypt(s_i, self.S, params) for s_i in self.s]
        self.ksk = ks_keygen(self.s_big, self.s, params)


def mod_switch_lwe(ct, params):

    two_N = 2 * params.N

    a, b = ct

    a_ms = [mod_switch(x, params.q, two_N) for x in a]
    b_ms = mod_switch(b, params.q, two_N)

    return a_ms, b_ms


def test_polynomial(f, params):
    """
    v[j] = Delta * f(j // box) for j in [0, N). f maps Z_p -> Z_p.
    """

    return [encode(f(j // params.box) % params.p, params) for j in range(params.N)]


def blind_rotate(a_ms, b_ms, v, bsk, params, trace=None):
    """
    Returns a GLWE encryption of X^-(b~ - <a~, s> + h) * v.

    If trace is a list, (label, ACC) pairs are appended after every step.
    """

    q = params.q

    h = params.box // 2

    acc = glwe_trivial(monomial_mul(v, -(b_ms + h), q), params)

    if trace is not None:
        trace.append(("init", acc))

    for i, a_i in enumerate(a_ms):

        # X^0 * ACC = ACC: the CMux would pick between two equal values
        if a_i != 0:

            rotated = glwe_rotate(acc, a_i, q)

            acc = cmux(bsk[i], acc, rotated, params)

        if trace is not None:
            trace.append((f"step {i}", acc))

    return acc


def programmable_bootstrap(ct, f, keys, params, trace=None):
    """
    LWE(m) under keys.s  ->  LWE(f(m)) under keys.s.

    If trace is a dict it is filled with every intermediate value.
    """

    a_ms, b_ms = mod_switch_lwe(ct, params)

    v = test_polynomial(f, params)

    acc_trace = [] if trace is not None else None

    acc = blind_rotate(a_ms, b_ms, v, keys.bsk, params, acc_trace)

    big = sample_extract(acc, params)

    out = keyswitch(big, keys.ksk, params)

    if trace is not None:
        trace["a_ms"] = a_ms
        trace["b_ms"] = b_ms
        trace["v"] = v
        trace["acc"] = acc_trace
        trace["extracted"] = big
        trace["out"] = out

    return out


def bootstrap(ct, keys, params):
    """
    Plain bootstrap: refresh the noise, keep the message (f = identity).
    """

    return programmable_bootstrap(ct, lambda m: m, keys, params)

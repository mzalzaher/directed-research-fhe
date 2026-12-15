from scheme import encrypt, decrypt


# ------------------------------------------------------------
# Toy Bootstrapping
# ------------------------------------------------------------

def bootstrap_toy(ciphertext, public_key, secret_key):

    # NOT real bootstrapping, directly uses the secrety key.

    plaintext, _ = decrypt(ciphertext, secret_key)

    fresh_ciphertext = encrypt(plaintext, public_key)

    return fresh_ciphertext

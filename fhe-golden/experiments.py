from params import N, t
from poly import poly_mul
from scheme import decrypt
from noise import measure_noise
from operations import ciphertext_add, ciphertext_mul
from bootstrap import bootstrap_toy


# ============================================================
# OPTION 1
# Repeated Homomorphic Addition
# ============================================================

def run_addition_test(message, base_ciphertext, secret_key):

    current_ciphertext = base_ciphertext

    level = 1
    max_levels = 1000

    print()
    print("Repeated Homomorphic Addition")
    print("-----------------------------------")

    while level <= max_levels:

        decrypted_message, v = decrypt(current_ciphertext, secret_key)

        expected_message = []

        for i in range(N):

            value = (level * message[i]) % t

            expected_message.append(value)

        noise = measure_noise(v, expected_message)

        abs_noise = []

        for x in noise:

            value = abs(x)

            abs_noise.append(value)

        max_noise = max(abs_noise)

        print("Level:", level, "| Expected:", expected_message, "| Decrypted:", decrypted_message, "| Noise:", noise, "| Max Noise:", max_noise)

        if decrypted_message != expected_message:

            print()
            print("DECRYPTION FAILED")
            print("Failure level:", level)

            break

        current_ciphertext = ciphertext_add(current_ciphertext, base_ciphertext)

        level += 1


# ============================================================
# OPTION 2
# Repeated Homomorphic Multiplication
# ============================================================

def run_multiplication_test(message, base_ciphertext, secret_key, relin_keys):

    current_ciphertext = base_ciphertext

    expected_message = message[:]

    level = 1
    max_levels = 100

    print()
    print("Repeated Homomorphic Multiplication")
    print("-----------------------------------")

    while level <= max_levels:

        decrypted_message, v = decrypt(current_ciphertext, secret_key)

        noise = measure_noise(v, expected_message)

        abs_noise = []

        for x in noise:

            value = abs(x)

            abs_noise.append(value)

        max_noise = max(abs_noise)

        print("Level:", level, "| Expected:", expected_message, "| Decrypted:", decrypted_message, "| Noise:", noise, "| Max Noise:", max_noise)

        if decrypted_message != expected_message:

            print()
            print("DECRYPTION FAILED")
            print("Failure level:", level)

            break

        current_ciphertext = ciphertext_mul(current_ciphertext, base_ciphertext, relin_keys)

        expected_message = poly_mul(expected_message, message, t)

        level += 1


# ============================================================
# OPTION 3
# Multiplication with Toy Bootstrapping
# ============================================================

def run_bootstrap_test(message, base_ciphertext, public_key, secret_key, relin_keys):

    current_ciphertext = base_ciphertext

    expected_message = message[:]

    level = 1
    max_levels = 30

    # Bootstrap before we approach the ~10240
    # decoding boundary for these parameters.
    BOOTSTRAP_THRESHOLD = 3000

    print()
    print("Repeated Multiplication with Toy Bootstrapping")
    print("------------------------------------------------")

    while level <= max_levels:

        # ----------------------------------------------------
        # Decrypt and inspect current ciphertext
        # ----------------------------------------------------

        decrypted_message, v = decrypt(current_ciphertext, secret_key)

        noise = measure_noise(v, expected_message)

        abs_noise = []

        for x in noise:

            value = abs(x)

            abs_noise.append(value)

        max_noise = max(abs_noise)

        print("Level:", level, "| Expected:", expected_message, "| Decrypted:", decrypted_message, "| Noise:", noise, "| Max Noise:", max_noise)

        # ----------------------------------------------------
        # Check whether failure already happened
        # ----------------------------------------------------

        if decrypted_message != expected_message:

            print()
            print("DECRYPTION FAILED")
            print("Failure level:", level)

            break

        # ----------------------------------------------------
        # Toy bootstrap if noise is getting large
        # ----------------------------------------------------

        if max_noise >= BOOTSTRAP_THRESHOLD:

            print()
            print("*** TOY BOOTSTRAP ***")
            print("Noise before bootstrap:", max_noise)

            current_ciphertext = bootstrap_toy(current_ciphertext, public_key, secret_key)

            # Measure refreshed ciphertext noise
            refreshed_message, refreshed_v = decrypt(current_ciphertext, secret_key)

            refreshed_noise = measure_noise(refreshed_v, expected_message)

            refreshed_abs_noise = []

            for x in refreshed_noise:

                value = abs(x)

                refreshed_abs_noise.append(value)

            refreshed_max_noise = max(refreshed_abs_noise)

            print("Noise after bootstrap:", refreshed_max_noise)

            print()

        # ----------------------------------------------------
        # Continue homomorphic multiplication
        # ----------------------------------------------------

        current_ciphertext = ciphertext_mul(current_ciphertext, base_ciphertext, relin_keys)

        expected_message = poly_mul(expected_message, message, t)

        level += 1


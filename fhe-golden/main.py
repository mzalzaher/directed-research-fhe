import random

from params import N, SEED
from scheme import keygen, encrypt
from relin import relin_keygen
from experiments import run_addition_test, run_multiplication_test, run_bootstrap_test


def main():

    random.seed(SEED)

    # ------------------------------------------------------------
    # Test Selection
    # ------------------------------------------------------------

    print()
    print("Select test:")
    print("1 - Repeated Homomorphic Addition")
    print("2 - Repeated Homomorphic Multiplication")
    print("3 - Multiplication with Toy Bootstrapping")
    print()

    choice = input("Enter 1, 2, or 3: ")

    # Plaintext polynomial: the pattern 1, 0, 1, 1 repeated to length N
    message = ([1, 0, 1, 1] * N)[:N]

    # ------------------------------------------------------------
    # Generate Keys
    # ------------------------------------------------------------

    public_key, secret_key = keygen()

    relin_keys = relin_keygen(secret_key)

    # ------------------------------------------------------------
    # Encrypt Base Message
    # ------------------------------------------------------------

    base_ciphertext = encrypt(message, public_key)

    # ------------------------------------------------------------
    # Run Selected Test
    # ------------------------------------------------------------

    if choice == "1":

        run_addition_test(message, base_ciphertext, secret_key)

    elif choice == "2":

        run_multiplication_test(message, base_ciphertext, secret_key, relin_keys)

    elif choice == "3":

        run_bootstrap_test(message, base_ciphertext, public_key, secret_key, relin_keys)

    else:

        print("Invalid selection.")


if __name__ == "__main__":
    main()

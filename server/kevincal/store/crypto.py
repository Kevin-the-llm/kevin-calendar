"""Encryption at rest for the store.

One 32-byte key comes from KEVINCAL_STORE_KEY (base64). HKDF turns it into a
separate key for each job:

  seal   AES-256-GCM for every word a person typed or imported.
  blind  HMAC-SHA256 tokens, to look something up without a readable copy.

Each sealed value is bound to its table, row and column, so a value copied to
another place does not open.

Make a key with: python -m kevincal.store.crypto
"""

import base64
import binascii
import hashlib
import hmac
import os

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

KEY_SETTING = "KEVINCAL_STORE_KEY"
KEY_BYTES = 32
NONCE_BYTES = 12
FORMAT_VERSION = b"\x01"


class StoreKeyError(ValueError):
    """The store key is missing, malformed, or not this store's key."""


class Keyring:
    """Seals, opens and blinds with keys made from the store key."""

    def __init__(self, store_key):
        if len(store_key) != KEY_BYTES:
            raise StoreKeyError(f"The store key must be {KEY_BYTES} bytes.")
        self._cipher = AESGCM(_derive_key(store_key, b"kevincal/store/seal/v1"))
        self._blind_key = _derive_key(store_key, b"kevincal/store/blind/v1")

    @classmethod
    def from_environment(cls, environment):
        """Reads the key from KEVINCAL_STORE_KEY."""
        encoded_key = environment.get(KEY_SETTING, "").strip()
        if not encoded_key:
            raise StoreKeyError(f"{KEY_SETTING} is not set.")
        try:
            store_key = base64.b64decode(encoded_key, validate=True)
        except binascii.Error:
            raise StoreKeyError(f"{KEY_SETTING} is not valid base64.") from None
        return cls(store_key)

    def seal(self, plaintext, place):
        """Encrypts bytes and binds them to a place like "people:u_x:data"."""
        nonce = os.urandom(NONCE_BYTES)
        return FORMAT_VERSION + nonce + self._cipher.encrypt(nonce, plaintext, place.encode())

    def open(self, sealed, place):
        """Decrypts what seal() made. Raises InvalidTag for a wrong key or place."""
        if sealed[:1] != FORMAT_VERSION:
            raise StoreKeyError("Unknown sealed format.")
        nonce = sealed[1:1 + NONCE_BYTES]
        ciphertext = sealed[1 + NONCE_BYTES:]
        return self._cipher.decrypt(nonce, ciphertext, place.encode())

    def blind(self, scope, value):
        """Returns a stable token for a value that nobody can read back."""
        message = scope.encode() + b"\x00" + value.encode()
        return hmac.new(self._blind_key, message, hashlib.sha256).hexdigest()[:32]


def _derive_key(store_key, purpose):
    """Makes the key for one job from the store key."""
    return HKDF(algorithm=hashes.SHA256(), length=KEY_BYTES, salt=None, info=purpose).derive(store_key)


def make_store_key():
    """Returns a new random store key in base64."""
    return base64.b64encode(os.urandom(KEY_BYTES)).decode()


if __name__ == "__main__":
    print(make_store_key())

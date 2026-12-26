#!/usr/bin/env python3
"""Reads a password on stdin and prints its PostgreSQL SCRAM-SHA-256 verifier, so the password itself is never sent."""
import base64, hashlib, hmac, os, sys
pw = sys.stdin.readline().strip().encode()
assert len(pw) >= 24, "use a long random password"
b64 = lambda b: base64.b64encode(b).decode()
salt, n = os.urandom(16), 4096
salted = hashlib.pbkdf2_hmac("sha256", pw, salt, n)
stored = hashlib.sha256(hmac.digest(salted, b"Client Key", "sha256")).digest()
print(f"SCRAM-SHA-256${n}:{b64(salt)}${b64(stored)}:{b64(hmac.digest(salted, b'Server Key', 'sha256'))}")

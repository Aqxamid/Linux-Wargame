#!/usr/bin/env bash
# Level 01 Provisioning Script
# Generates ~/vault with nested directories and decoys so that exactly one file
# is human-readable, 1033 bytes in size, and not executable.

set -euo pipefail

if [[ -z "${BANDIT_NEXT_PASSWORD:-}" ]]; then
    echo "ERROR: BANDIT_NEXT_PASSWORD is required for ${BANDIT_LEVEL_ID}" >&2
    exit 1
fi

python3 - <<'PYEOF'
import hashlib
import os
import random

home = os.environ["BANDIT_HOME"]
participant = os.environ["BANDIT_PARTICIPANT"]
password = os.environ["BANDIT_NEXT_PASSWORD"]

seed_bytes = hashlib.sha256(f"{participant}:level-01:{password}".encode("utf-8")).digest()
rng = random.Random(int.from_bytes(seed_bytes, "big"))

vault_dir = os.path.join(home, "vault")
os.makedirs(vault_dir, exist_ok=True)

target_subdir_idx = rng.randrange(20)
target_filename = ".entry_key"

def make_ascii_padding(text: str, total_bytes: int) -> bytes:
    body = text.encode("ascii")
    if len(body) >= total_bytes:
        raise ValueError("Payload exceeds target byte size")
    lines = [body]
    remaining = total_bytes - len(body)
    while remaining > 0:
        if remaining <= 64:
            lines.append(b"." * (remaining - 1) + b"\n")
            remaining = 0
        else:
            lines.append(b"." * 63 + b"\n")
            remaining -= 64
    result = b"".join(lines)
    assert len(result) == total_bytes
    return result

def make_binary_1033() -> bytes:
    prefix = b"\x00\xff\x81\xfe\x00\x7f\x90\x00"
    rest = bytes(rng.randrange(256) for _ in range(1033 - len(prefix)))
    return prefix + rest

for i in range(20):
    subdir = os.path.join(vault_dir, f"sector_{i:02d}")
    os.makedirs(subdir, exist_ok=True)
    os.chmod(subdir, 0o755)

    # 1. Binary non-readable 1033-byte decoys
    for b_idx in range(2):
        fpath = os.path.join(subdir, f"-blob_{b_idx}")
        with open(fpath, "wb") as fh:
            fh.write(make_binary_1033())
        os.chmod(fpath, 0o644)

    # 2. Human-readable wrong-size non-executable decoys
    for w_idx, size in enumerate([512, 1032, 1034]):
        fpath = os.path.join(subdir, f".note_{w_idx}")
        with open(fpath, "wb") as fh:
            fh.write(make_ascii_padding(f"decoy entry {i}-{w_idx}\n", size))
        os.chmod(fpath, 0o644)

    # 3. Human-readable 1033-byte EXECUTABLE decoy
    exec_path = os.path.join(subdir, "runner_bin")
    with open(exec_path, "wb") as fh:
        fh.write(make_ascii_padding("#!/bin/sh\necho not-this-file\n", 1033))
    os.chmod(exec_path, 0o755)

    # 4. Target file in the chosen subdirectory
    if i == target_subdir_idx:
        target_path = os.path.join(subdir, target_filename)
        with open(target_path, "wb") as fh:
            fh.write(make_ascii_padding(f"{password}\n", 1033))
        os.chmod(target_path, 0o644)
PYEOF

chown -R "${BANDIT_USER}:${BANDIT_USER}" "${BANDIT_HOME}/vault"

#!/usr/bin/env bash
# Level 02 Provisioning Script
# Generates ~/capture.dat containing mixed binary data and readable strings where
# only a few lines are preceded by several '=' characters.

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

seed_bytes = hashlib.sha256(f"{participant}:level-02:{password}".encode("utf-8")).digest()
rng = random.Random(int.from_bytes(seed_bytes, "big"))

safe_bytes = bytes(b for b in range(256) if b != 0x3D)

def binary_chunk(length: int) -> bytes:
    return b"\x00\xff\x00" + bytes(rng.choice(safe_bytes) for _ in range(length))

chunks = []
markers = [
    b"\x00\n========== the\n\x00",
    b"\x00\n========== password\n\x00",
    b"\x00\n========== is\n\x00",
    f"\x00\n========== {password}\n\x00".encode("ascii"),
]

noise_words = [
    b"kernelBufferInit",
    b"checksumMismatch",
    b"frameHeaderSync",
    b"streamOffsetZero",
    b"unalignedPointer",
    b"sectorBoundary",
]

marker_positions = sorted(rng.sample(range(6, 38), len(markers)))
marker_idx = 0

for block in range(42):
    chunks.append(binary_chunk(rng.randint(800, 1400)))
    if block in marker_positions and marker_idx < len(markers):
        chunks.append(markers[marker_idx])
        marker_idx += 1
    elif rng.random() < 0.45:
        word = rng.choice(noise_words)
        chunks.append(b"\x00" + word + f"{rng.randint(100, 999)}".encode("ascii") + b"\x00")

data_path = os.path.join(home, "capture.dat")
with open(data_path, "wb") as fh:
    fh.write(b"".join(chunks))

os.chmod(data_path, 0o644)
PYEOF

chown "${BANDIT_USER}:${BANDIT_USER}" "${BANDIT_HOME}/capture.dat"

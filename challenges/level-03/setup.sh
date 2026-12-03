#!/usr/bin/env bash
# Level 03 Provisioning Script
# Generates ~/ledger.log where all lines share the same congratulatory template,
# decoy lines repeat 10 times each, and exactly one line occurs only once.

set -euo pipefail

python3 - <<'PYEOF'
import hashlib
import os
import random
import secrets

home = os.environ["BANDIT_HOME"]
participant = os.environ["BANDIT_PARTICIPANT"]
code = (os.environ.get("BANDIT_NEXT_PASSWORD") or "").strip()
if not code:
    alphabet = "abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    code = "".join(secrets.choice(alphabet) for _ in range(12))

seed_bytes = hashlib.sha256(f"{participant}:level-03:{code}".encode("utf-8")).digest()
rng = random.Random(int.from_bytes(seed_bytes, "big"))

alphabet = "abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"
code_len = len(code)

used_codes = {code}
decoy_lines = []
while len(decoy_lines) < 1000:
    decoy_code = "".join(rng.choice(alphabet) for _ in range(code_len))
    if decoy_code in used_codes:
        continue
    used_codes.add(decoy_code)
    line = f"Congratulations {participant}! You completed Linux Wargame! [Code: {decoy_code}]"
    decoy_lines.extend([line] * 10)

unique_line = f"Congratulations {participant}! You completed Linux Wargame! [Code: {code}]"
all_lines = decoy_lines + [unique_line]
rng.shuffle(all_lines)

data_path = os.path.join(home, "ledger.log")
with open(data_path, "w", encoding="utf-8") as fh:
    fh.write("\n".join(all_lines) + "\n")

os.chmod(data_path, 0o644)
PYEOF

chown "${BANDIT_USER}:${BANDIT_USER}" "${BANDIT_HOME}/ledger.log"

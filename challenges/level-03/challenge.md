# Level 03 (Final Level)

## Public Description

The completion message is stored in the file `ledger.log` and is the only line of text that occurs only once.

## Learning Objective

Practice sorting text files and filtering unique vs. duplicate lines (`sort`, `uniq`).

## Expected Environment Requirements

- Core utilities (`sort`, `uniq`).
- Participant account `<participant>-l3` with home directory `/srv/bandit/participants/<participant>-l3`.

---

## Instructor-Only Setup Notes

> **ADMINISTRATOR ONLY:** Do not publish this section on the static website.

- **Next Level Target:** `null` (final level; finding the unique line reveals a per-participant congratulatory completion message).
- **Verification ID Source:** `level-03.<participant>` in `secrets/challenge-passwords.conf` (passed via `BANDIT_NEXT_PASSWORD`).
- **Implementation:** `setup.sh` builds `${BANDIT_HOME}/ledger.log` with 100 decoy congratulatory lines repeated 10 times each plus 1 unique line containing the participant's completion message and verification code, shuffled randomly.

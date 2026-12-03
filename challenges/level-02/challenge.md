# Level 02 (Level 2 -> Level 3)

## Public Description

The password for the next level is stored in the file `capture.dat` in one of the few human-readable strings, preceded by several ‘=’ characters.

## Learning Objective

Practice extracting printable strings from binary/mixed data and filtering output (`strings`, `grep`).

## Expected Environment Requirements

- `binutils` (`strings`) and `grep`.
- Participant account `<participant>-l2` with home directory `/srv/bandit/participants/<participant>-l2`.

---

## Instructor-Only Setup Notes

> **ADMINISTRATOR ONLY:** Do not publish this section on the static website.

- **Next Level Target:** `level-03` (`<participant>-l3`).
- **Password Source:** `level-02.<participant>` in `secrets/challenge-passwords.conf`, passed via `BANDIT_NEXT_PASSWORD`.
- **Implementation:** `setup.sh` writes `${BANDIT_HOME}/capture.dat` filled with binary bytes (excluding `=` in noise), non-`=` readable noise strings, and a small set of `=`-prefixed readable phrases including the participant's unique password.

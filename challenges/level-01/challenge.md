# Level 01 (Level 1 -> Level 2)

## Public Description

The password for the next level is stored in a file somewhere under the `vault` directory and has all of the following properties:

- human-readable
- 1033 bytes in size
- not executable

## Learning Objective

Practice navigating nested directories and filtering files by type, exact byte size, and permissions (`find`, `file`, `ls`, `cd`, `cat`).

## Expected Environment Requirements

- Standard core utilities (`ls`, `cd`, `cat`, `du`, `findutils` `find`, `file`).
- Participant account `<participant>-l1` with home directory `/srv/bandit/participants/<participant>-l1`.

---

## Instructor-Only Setup Notes

> **ADMINISTRATOR ONLY:** Do not publish this section on the static website.

- **Next Level Target:** `level-02` (`<participant>-l2`).
- **Password Source:** `level-01.<participant>` in `secrets/challenge-passwords.conf`, passed via `BANDIT_NEXT_PASSWORD`.
- **Implementation:** `setup.sh` populates `${BANDIT_HOME}/vault/sector_00`..`sector_19` with binary `1033`-byte decoys, wrong-size ASCII decoys, executable `1033`-byte ASCII decoys, and one non-executable `1033`-byte ASCII file (`.entry_key`) containing the participant's unique password.

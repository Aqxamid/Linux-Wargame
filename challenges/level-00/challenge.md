# Level 00 (Level 0 -> Level 1)

## Public Description

Log into your Level 0 account via SSH, then find the password for the next level stored inside the file `start_here.note` located in the home directory.

## Learning Objective

Practice connecting via SSH and inspecting basic files in a Linux home directory (`ssh`, `ls`, `cat`).

## Expected Environment Requirements

- Standard core utilities (`ls`, `cat`).
- Participant account `<participant>-l0` with home directory `/srv/bandit/participants/<participant>-l0`.

---

## Instructor-Only Setup Notes

> **ADMINISTRATOR ONLY:** Do not publish this section on the static website.

- **Next Level Target:** `level-01` (`<participant>-l1`).
- **Password Source:** `level-00.<participant>` in `secrets/challenge-passwords.conf`, passed via `BANDIT_NEXT_PASSWORD`.
- **Implementation:** `setup.sh` writes `${BANDIT_HOME}/start_here.note` containing the participant's unique Level 1 password.

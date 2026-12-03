# Challenge Development Guide

Adding a new challenge level to **Linux Wargame** requires **no changes** to the provisioning scripts, Dockerfile, Nginx config, or SSH server config. You only:

1. Create a challenge directory under `challenges/`
2. Register the level in `config/manifest.yaml`
3. Add the level's public page & sidebar link in `website/challenges.html`
4. Configure passwords in `secrets/challenge-passwords.conf`
5. Rebuild, restart, and test

---

## 1. File Visibility Classification

Before writing any challenge, understand where files live and who can read them:

| Location | Classification | Who Can Access | Never Put Here |
|---|---|---|---|
| `website/` (`challenges.html`, `commands.html`, etc.) | **Public** | Anyone on the LAN | Passwords, solutions, hints revealing answers, `setup.sh` logic |
| `/srv/bandit/participants/<user>/` & `/srv/bandit/challenges/<level>/` | **Participant-readable** | Target participant (or level users if intended) | Other students' answers, admin scripts |
| `challenges/<level>/setup.sh`, `challenges/<level>/challenge.md`, `config/` | **Administrator-only** | Server admin & `root` inside container (`0700`) | Hardcoded plaintext answers (keep git-tracked files secret-free) |
| `secrets/initial-credentials.csv`, `secrets/challenge-passwords.conf` | **Secret** | Server admin & `root` init scripts only | Never commit to Git or copy into `website/` |

---

## 2. Step-by-Step: Adding a New Level (Example: `level-04`)

Suppose the current final level is `level-03` (`-l3`) and you want to add **Level 4** (`level-04`, suffix `l4`).

### Step 1: Create the Challenge Directory

Create `challenges/level-04/` with the standard layout:

```text
challenges/level-04/
├── challenge.md
├── setup.sh
└── files/
    └── .gitkeep
```

### Step 2: Author `challenges/level-04/challenge.md`

Separate public metadata from administrator-only notes:

```markdown
# Level 04 (Final Level)

## Public Description

Describe the task clearly here without revealing the answer or commands to copy-paste.

## Learning Objective

List the Linux skills practiced in this level.

## Expected Environment Requirements

- List required pre-installed utilities (e.g., `tar`, `gzip`, `grep`).
- Participant account `<participant>-l4`.

---

## Instructor-Only Setup Notes

> **ADMINISTRATOR ONLY:** Do not publish this section on the static website.

- **Next Level Target:** `null` (or `level-05` if another level follows).
- **Password Source:** `level-04.<participant>` in `secrets/challenge-passwords.conf`.
- **Verification Steps:** Describe how an instructor verifies the level works.
```

> **Offline Package Note:** `setup.sh` runs at container startup offline. Never call `apt-get install` inside `setup.sh`. If a new level needs an OS package not already in [docker/Dockerfile](../docker/Dockerfile), add it to `docker/Dockerfile` while connected to the internet and rebuild before going offline.

### Step 3: Write `challenges/level-04/setup.sh`

`scripts/run-challenges.sh` executes `setup.sh` once per participant with the following environment variables exported in a subshell:

| Variable | Example Value | Description |
|---|---|---|
| `BANDIT_LEVEL_ID` | `level-04` | Level `id` from `config/manifest.yaml` |
| `BANDIT_LEVEL_SUFFIX` | `l4` | SSH account suffix (`<participant>-l4`) |
| `BANDIT_PARTICIPANT` | `student01` | Base participant identifier |
| `BANDIT_USER` | `student01-l4` | Target Linux username for this level |
| `BANDIT_HOME` | `/srv/bandit/participants/student01-l4` | Isolated `0700` home directory |
| `BANDIT_FILES_DIR` | `/opt/bandit/challenges/level-04/files` | Static challenge files directory |
| `BANDIT_CHALLENGE_RUNTIME_DIR` | `/srv/bandit/challenges/level-04` | Shared runtime directory (if needed) |
| `BANDIT_NEXT_LEVEL_ID` | `""` or `level-05` | `next_level` ID, or empty when `null` |
| `BANDIT_NEXT_USER` | `""` or `student01-l5` | Next Linux account, or empty when `null` |
| `BANDIT_NEXT_PASSWORD` | `<secret>` | Per-participant password from `secrets/challenge-passwords.conf` |
| `BANDIT_IS_FIRST_PARTICIPANT` | `1` or `0` | `1` on the first participant in roster (useful for one-time shared setup) |

Generic, non-solution-specific `challenges/level-04/setup.sh` template:

```bash
#!/usr/bin/env bash
set -euo pipefail

# Example: copy static assets from files/ (excluding .gitkeep) into participant home
if [[ -d "${BANDIT_FILES_DIR}" ]]; then
    while IFS= read -r -d '' item; do
        base="$(basename "${item}")"
        cp -a "${item}" "${BANDIT_HOME}/${base}"
        chown -R "${BANDIT_USER}:${BANDIT_USER}" "${BANDIT_HOME}/${base}"
    done < <(find "${BANDIT_FILES_DIR}" -mindepth 1 -maxdepth 1 ! -name '.gitkeep' -print0)
fi

# Example: place a participant-specific artifact using BANDIT_NEXT_PASSWORD
# (for a level that unlocks level-05, enforce BANDIT_NEXT_PASSWORD is non-empty)
cat <<EOF > "${BANDIT_HOME}/challenge_note.txt"
Welcome ${BANDIT_PARTICIPANT}!
Verification code: ${BANDIT_NEXT_PASSWORD:-COMPLETED}
EOF

chown "${BANDIT_USER}:${BANDIT_USER}" "${BANDIT_HOME}/challenge_note.txt"
chmod 0644 "${BANDIT_HOME}/challenge_note.txt"
```

### Step 4: Register the Level in `config/manifest.yaml`

Open [config/manifest.yaml](../config/manifest.yaml). Update the previous final level's `next_level` from `null` to `level-04`, and append the new `level-04` entry:

```yaml
levels:
  - id: level-00
    username_suffix: l0
    directory: challenges/level-00
    setup: setup.sh
    next_level: level-01

  - id: level-01
    username_suffix: l1
    directory: challenges/level-01
    setup: setup.sh
    next_level: level-02

  - id: level-02
    username_suffix: l2
    directory: challenges/level-02
    setup: setup.sh
    next_level: level-03

  - id: level-03
    username_suffix: l3
    directory: challenges/level-03
    setup: setup.sh
    next_level: level-04

  - id: level-04
    username_suffix: l4
    directory: challenges/level-04
    setup: setup.sh
    next_level: null
```

`scripts/validate-config.sh` automatically enforces:
- Unique `id` and `username_suffix`
- Combined `<participant>-<suffix>` length `<= 32` characters
- `directory` stays inside `challenges/` (no `..` traversal)
- `challenge.md` and `setup.sh` exist
- No broken `next_level` links, duplicates, or cycles

### Step 5: Edit `website/challenges.html`

Open [website/challenges.html](../website/challenges.html) and make **three edits**:

1. **Add the sidebar entry** inside `<ul class="sidebar-list js-level-nav">`:
   Update the previous final level label (`Level 3` -> `Level 3 &rarr; Level 4`) if Level 3 now unlocks Level 4, and add `Level 4`:
   ```html
          <li><a href="#level-02">Level 2 &rarr; Level 3</a></li>
          <li><a href="#level-03">Level 3 &rarr; Level 4</a></li>
          <li><a href="#level-04">Level 4</a></li>
   ```

2. **Update Level 3's heading and pager link** (inside `<section id="level-03">`):
   ```html
          <h1>Level 3 &rarr; Level 4</h1>
          ...
          <div class="level-pager">
            <a href="#level-02">&larr; Level 2 &rarr; Level 3</a>
            <a href="#level-04">Level 4 &rarr;</a>
          </div>
   ```

3. **Add the new `<section id="level-04" class="level-panel">` block** before the closing template comment:
   ```html
        <!-- LEVEL 4 (Final Level) -->
        <section id="level-04" class="level-panel">
          <h1>Level 4</h1>

          <h2>Level Goal</h2>
          <p>
            Describe the public goal for Level 4 here (never include answers or passwords).
          </p>

          <h2>Commands you may need to solve this level</h2>
          <div class="cmd-chips">
            <a class="cmd-chip" href="commands.html#ls">ls</a>
            <a class="cmd-chip" href="commands.html#cat">cat</a>
          </div>

          <h2>Helpful Reading Material</h2>
          <ul>
            <li><a href="commands.html#man">Using Manual Pages (man)</a></li>
          </ul>

          <div class="level-pager">
            <a href="#level-03">&larr; Level 3 &rarr; Level 4</a>
            <span></span>
          </div>
        </section>
   ```

*(Optional)* If Level 4 uses a Linux command not yet listed in [website/commands.html](../website/commands.html), add a `<a class="cmd-btn" href="#newcmd">newcmd</a>` button and matching `<section id="newcmd" class="cmd-panel">` entry in `website/commands.html`.

### Step 6: Configure Passwords in `secrets/challenge-passwords.conf`

Because `level-03` now has `next_level: level-04`, `validate-config.sh` requires a password for every participant at `level-03` (used to set each `*-l4` account's SSH password), and optionally `level-04.<participant>` for the final verification message.

Either:
- **Regenerate all challenge secrets** cleanly (overwriting existing challenge passwords):
  ```powershell
  docker run --rm -v "${PWD}/secrets:/etc/bandit/secrets:rw" --entrypoint /opt/bandit/scripts/generate-credentials.sh bandit-lan:latest --challenges-only --force
  ```
- **Or append entries manually** in `secrets/challenge-passwords.conf` (preserving existing `level-00`..`level-02` passwords):
  ```ini
  level-03.student01=YourUniquePass01
  level-03.student02=YourUniquePass02
  # ... through all configured participants (or level-03=<shared> for testing)
  ```

### Step 7: Build, Start, Test, and Validate Reset

```powershell
# Rebuild image (reuses cached apt layer even offline)
docker compose build

# Recreate running container with updated image
docker compose up -d --force-recreate

# Check initialization logs
docker compose logs --tail=30

# Verify new accounts exist (e.g. student01-l4)
docker exec bandit-lan id student01-l4

# Test SSH login and challenge completion as student01-l4
ssh student01-l4@127.0.0.1 -p 2220

# Verify restart resets any edits inside student01-l4's home
docker compose restart
```

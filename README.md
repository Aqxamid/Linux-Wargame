# Linux Wargame

A lightweight, self-hosted, offline-capable Linux wargame designed for 10–15 simultaneous classroom participants over a wired Local Area Network (LAN), inspired by OverTheWire Bandit.

Participants connect from Ubuntu VirtualBox virtual machines via SSH, inspect Linux challenge environments, discover unique per-participant passwords, and use each discovered password directly as the SSH credential for the next level.

---

## Table of Contents

1. [Project Overview](#1-project-overview)
2. [Architecture & Network Topology](#2-architecture--network-topology)
3. [Required Applications](#3-required-applications)
4. [Server Installation Guide](#4-server-installation-guide)
5. [Deployment & Offline Operation](#5-deployment--offline-operation)
6. [Network & Windows Firewall Setup](#6-network--windows-firewall-setup)
7. [Participant Guide](#7-participant-guide)
8. [Reset Behavior](#8-reset-behavior)
9. [Challenge Development Guide](#9-challenge-development-guide)
10. [Troubleshooting](#10-troubleshooting)

---

## 1. Project Overview

### Main Objectives

- Deliver a single-container Debian Linux SSH wargame running on a Windows 10/11 host.
- Support 10–15 simultaneous participants with isolated Linux accounts and home directories.
- Enforce password-based progression across levels with **unique per-participant passwords** (preventing answer sharing while keeping solution techniques identical).
- Serve a fast, zero-CDN static website (**Home**, **Challenges**, and offline **Commands** mini-manual) via Nginx.
- Automatically restore all accounts, challenge files, permissions, scratch directories, and passwords on every container restart.
- Operate 100% offline during classroom gameplay after initial image preparation.

### Gameplay Flow

```text
student01-l0  (initial password from instructor -> secrets/initial-credentials.csv)
      |
      | inspects ~/start_here.note -> discovers unique Level 1 password
      v
student01-l1  (logs in via SSH using Level 0 answer)
      |
      | searches ~/vault -> discovers unique Level 2 password
      v
student01-l2  (logs in via SSH using Level 1 answer)
      |
      | extracts readable strings from ~/capture.dat -> discovers unique Level 3 password
      v
student01-l3  (logs in via SSH using Level 2 answer)
      |
      | filters unique line in ~/ledger.log -> displays congratulatory completion message
```

### Technology Stack

| Side | Technology | Purpose |
|---|---|---|
| **Server Host** | Windows 10/11, WSL2, Docker Desktop, Git | Container host and source management |
| **Container** | Debian `bookworm-slim`, OpenSSH, Nginx, Supervisor, Bash, Python 3 + PyYAML | Single-container SSH + static website runtime |
| **Participant** | Oracle VirtualBox, Ubuntu Desktop, OpenSSH Client (`ssh`) | Student workstation connecting over bridged LAN |

### Out-of-Scope / Excluded Features

By design, this system excludes per-participant Docker containers.

---

## 2. Architecture & Network Topology

### Network Topology

```text
                  ROUTER (LAN Gateway; Internet not required during play)
                         |
                   NETWORK SWITCH (Wired Ethernet)
                         |
          +--------------+--------------+
          |                             |
      SERVER PC                   STUDENT PCs (1..15)
    Windows 10/11                    Windows 10/11
   Docker Desktop (WSL2)        VirtualBox (Bridged Adapter)
   Container: bandit-lan              Ubuntu Desktop VM
    |-- SSH   (:2220 -> 22)  <--- LAN --->  ssh student01-l0@<SERVER_IP> -p 2220
    +-- Nginx (:3000 -> 80)  <--- LAN --->  http://<SERVER_IP>:3000
```

### Single-Container Internal Architecture

- **Resource Limits ([docker-compose.yml](docker-compose.yml)):** `mem_limit: 2g`, `cpus: 2.0`, `pids_limit: 256`, `init: true`, `restart: unless-stopped`, non-privileged mode, no Docker socket mount.
- **Process Supervision ([docker/supervisord.conf](docker/supervisord.conf)):** Manages `sshd -D -e` (`0.0.0.0:22`) and `nginx` (`0.0.0.0:80`).
- **Directory Separation:**
  - `/opt/bandit/` (`0700 root:root`): Immutable baked `config/`, `scripts/`, `challenges/`, and `website/`.
  - `/etc/bandit/secrets/` (inside `0700 root:root /etc/bandit/`): Read-only bind mount of `./secrets/`.
  - `/srv/bandit/participants/<username>` (`0700 <user>:<user>`): Isolated runtime home directories (`UID >= 20001`).
  - `/var/www/bandit/` (`0755 root:www-data`): Static website files served by Nginx.

See [docs/architecture.md](docs/architecture.md) for the complete architectural breakdown.

---

## 3. Required Applications

### Server Computer (Instructor / Lab Server)

1. **Windows 10 or Windows 11 (64-bit)** with hardware virtualization enabled in BIOS/UEFI.
2. **WSL2 (Windows Subsystem for Linux 2):** [Microsoft WSL Installation Guide](https://learn.microsoft.com/en-us/windows/wsl/install)
3. **Docker Desktop for Windows (WSL2 backend):** [Docker Desktop Download](https://www.docker.com/products/docker-desktop/)
4. **Git for Windows:** [Git for Windows Download](https://git-scm.com/download/win)

### Participant Computer (Student Workstation)

1. **Oracle VirtualBox:** [VirtualBox Downloads](https://www.virtualbox.org/wiki/Downloads)
2. **Ubuntu Desktop ISO (22.04 LTS or 24.04 LTS):** [Ubuntu Desktop Download](https://ubuntu.com/download/desktop)
3. **Ubuntu Desktop Virtual Machine** configured with **Bridged Adapter** networking on the wired Ethernet NIC.
4. **OpenSSH Client (`openssh-client`):** Pre-installed on most Ubuntu Desktop installs; verify/install while internet is available before class.

---

## 4. Server Installation Guide

Run the following steps on the Windows server while internet access is still available to download base packages and build the Docker image.

### Step 1: Enable WSL2 and Configure Docker Desktop

Open PowerShell as Administrator:

```powershell
wsl --install
wsl --set-default-version 2
```

Reboot if prompted, install **Docker Desktop**, open **Settings → General**, and confirm **Use the WSL 2 based engine** is enabled (running Linux containers, not Windows containers).

### Step 2: Clone the Repository

```powershell
git clone <YOUR_REPO_URL> bandit
cd bandit
```

> **Windows Line-Ending Protection:** [.gitattributes](.gitattributes) enforces `LF` line endings for scripts and configs, and [docker/Dockerfile](docker/Dockerfile) strips any accidental `\r` bytes during image build.

### Step 3: Configure Participant Accounts

Inspect [config/participants.example](config/participants.example). By default it provisions 15 participants (`student01` through `student15`), creating 60 accounts across the 4 initial levels (`l0`–`l3`).

To customize the count or usernames without modifying tracked defaults, copy it to `config/participants.conf` (gitignored):

```powershell
Copy-Item config\participants.example config\participants.conf
```

Edit `config/participants.conf` using either range mode or an explicit list:

```ini
# Option A: range mode (student01 .. student12)
PARTICIPANT_MODE=range
PARTICIPANT_PREFIX=student
PARTICIPANT_COUNT=12
PARTICIPANT_PADDING=2

# Option B: explicit list
# PARTICIPANT_MODE=list
# PARTICIPANT_LIST=alice,bob,carol
```

### Step 4: Build the Docker Image

```powershell
docker compose build
```

### Step 5: Generate Secret Files (Administrator-Only)

Generate Level 0 starter credentials (`secrets/initial-credentials.csv`) and unique per-participant challenge progression passwords (`secrets/challenge-passwords.conf`) into the gitignored `secrets/` directory:

```powershell
# Recommended classroom flow matching the Level 0 webpage starter password (`linuxwargame0`)
# while keeping every participant's Level 1-3 answers unique:
docker run --rm -v "${PWD}/secrets:/etc/bandit/secrets:rw" --entrypoint /opt/bandit/scripts/generate-credentials.sh bandit-lan:latest --initial-password linuxwargame0 --with-challenges

# Alternative: generate unique random Level 0 passwords per student as well
# docker run --rm -v "${PWD}/secrets:/etc/bandit/secrets:rw" --entrypoint /opt/bandit/scripts/generate-credentials.sh bandit-lan:latest --with-challenges
```

To regenerate only one file later, use `--force` (plus `--challenges-only` if keeping existing Level 0 credentials):

```powershell
# Regenerate only challenge progression passwords (keeps initial-credentials.csv unchanged)
docker run --rm -v "${PWD}/secrets:/etc/bandit/secrets:rw" --entrypoint /opt/bandit/scripts/generate-credentials.sh bandit-lan:latest --challenges-only --force
```

> **Security:** Never copy `secrets/initial-credentials.csv` or `secrets/challenge-passwords.conf` into `website/` or commit them to Git. Note that exposing `linuxwargame0` on the Level 0 webpage is an intentional classroom convenience so students can begin Level 0 immediately, while all discovered passwords from Level 0 onward remain unique per participant inside `secrets/challenge-passwords.conf`.

### Step 6: Check the Server LAN IP Address

```powershell
ipconfig
```

Note the IPv4 address of the wired Ethernet adapter connected to the classroom switch (for example `192.168.1.100`). Do not hardcode an assumed subnet; always verify the router's actual LAN IP.

### Step 7: Start and Verify the Server

```powershell
docker compose up -d
docker compose ps
docker compose logs --tail=30
docker exec bandit-lan supervisorctl status
```

Verify both services locally on the server:

```powershell
# Check static website (expect HTTP 200 OK)
curl.exe -sI http://127.0.0.1:3000/

# Test Level 0 SSH login (enter student01-l0 password from secrets/initial-credentials.csv)
ssh student01-l0@127.0.0.1 -p 2220
```

---

## 5. Deployment & Offline Operation

### Standard Operations

```powershell
docker compose build                  # Build/rebuild image from Dockerfile and source directories
docker compose up -d                  # Start container in background
docker compose up -d --force-recreate # Recreate container after rebuilding image
docker compose ps                     # Inspect container state and port mappings
docker compose logs --tail=50         # Inspect initialization, SSH, and Nginx logs
docker compose restart                # Restart container and trigger automatic environment reset
docker compose down                   # Stop and remove container (leaves built image intact)
```

### `restart` vs. `build`

- **`docker compose restart`**: Stops and restarts the existing container, running [docker/entrypoint.sh](docker/entrypoint.sh) and [scripts/initialize.sh](scripts/initialize.sh) to wipe participant modifications and restore clean challenge files, permissions, and passwords from the already-built image.
- **`docker compose build` + `docker compose up -d --force-recreate`**: Rebuilds the image to pick up changes made on disk to `config/`, `challenges/`, `scripts/`, `website/`, or `docker/`.

### Offline Preparation & Rebuild Workflow

1. **While internet is available:** Run `docker compose build` once so Debian packages (`openssh-server`, `nginx`, `supervisor`, `python3-yaml`, `binutils`, `man-db`, `manpages`, and core utilities) are downloaded and cached in the early `Dockerfile` layer.
2. **After disconnecting from the internet:**
   - You can start, stop, and restart the container completely offline (`docker compose up -d`, `docker compose restart`, `docker compose down`).
   - If you edit `config/`, `challenges/`, or `website/` offline, `docker compose build` will **still succeed offline** by reusing the cached `apt-get` layer—just **never** pass `--no-cache` offline, and do not modify the `apt-get install` line in [docker/Dockerfile](docker/Dockerfile) while offline.
   - Verify no Ubuntu VM requires internet: install `openssh-client` on student VMs before going offline (`sudo apt update && sudo apt install -y openssh-client`).

---

## 6. Network & Windows Firewall Setup

### Physical & VirtualBox LAN Setup

1. Connect the server PC and all participant PCs to the same Ethernet switch.
2. On the server PC, configure a static LAN IP or DHCP reservation on the router so the server IP stays consistent throughout the session.
3. On each participant PC in **Oracle VirtualBox**:
   - Open VM **Settings → Network → Adapter 1**
   - Check **Enable Network Adapter**
   - Set **Attached to:** `Bridged Adapter`
   - Set **Name:** to the host's wired Ethernet controller (not Wi-Fi or VirtualBox Host-Only)
   - Boot Ubuntu VM and confirm it obtains an IP on the same LAN subnet (`ip -4 addr show`) and can ping the server (`ping -c 3 <SERVER_IP>`).

### Windows Firewall (LAN-Only Rules)

Never expose ports `2220` or `3000` to the public internet or configure Starlink WAN port forwarding. Restrict Windows Firewall rules strictly to your local LAN subnet (replace `192.168.1.0/24` with your actual classroom subnet):

Run in PowerShell as Administrator:

```powershell
New-NetFirewallRule `
  -DisplayName "Linux Wargame SSH (LAN Only)" `
  -Direction Inbound `
  -Protocol TCP `
  -LocalPort 2220 `
  -RemoteAddress 192.168.1.0/24 `
  -Profile Private `
  -Action Allow

New-NetFirewallRule `
  -DisplayName "Linux Wargame Web (LAN Only)" `
  -Direction Inbound `
  -Protocol TCP `
  -LocalPort 3000 `
  -RemoteAddress 192.168.1.0/24 `
  -Profile Private `
  -Action Allow
```

Test connectivity from an Ubuntu VM over the LAN:

```bash
curl -I http://<SERVER_IP>:3000
ssh student01-l0@<SERVER_IP> -p 2220
```

---

## 7. Participant Guide

Give participants the server's LAN IP (`<SERVER_IP>`), web URL `http://<SERVER_IP>:3000`, and their assigned workstation participant ID (`student01` through `student15`):

1. Start the **Ubuntu Desktop VM** (configured with **Bridged Adapter**).
2. Open a browser in Ubuntu and visit `http://<SERVER_IP>:3000` to view **Home**, **Challenges** (`Level 0` shows the host, port `2220`, starter username format `studentXX-l0`, and starter password `linuxwargame0`), and the offline **Commands** mini-manual.
3. Open **Terminal** in Ubuntu and verify `ssh -V` works.
4. Connect to Level 0 (`-l0`) using your assigned seat username (e.g. `student01-l0`) and starter password (`linuxwargame0`):
   ```bash
   ssh student01-l0@<SERVER_IP> -p 2220
   ```
5. Type `yes` if prompted to accept the host fingerprint, then enter `linuxwargame0` (characters do not display while typing).
6. Read the Level Goal on the **Challenges** page (`Level 0 -> Level 1`) and inspect `~/start_here.note` (`ls`, `cat`) to obtain your unique password for Level 1.
7. Exit the current SSH session and connect to the next level account (`-l1`):
   ```bash
   exit
   ssh student01-l1@<SERVER_IP> -p 2220
   ```
8. Repeat through `Level 1 -> Level 2` (`-l2`) and `Level 2 -> Level 3` (`-l3`) until you uncover your unique congratulatory completion message on Level 3.

---

## 8. Reset Behavior

Whenever the container starts or restarts (`docker compose restart`), [docker/entrypoint.sh](docker/entrypoint.sh) runs [scripts/initialize.sh](scripts/initialize.sh) before starting OpenSSH or Nginx:

1. **Validate (`validate-config.sh`):** Checks participant roster, `config/manifest.yaml`, challenge directories/scripts, `secrets/initial-credentials.csv`, and `secrets/challenge-passwords.conf`. Any error aborts startup with a non-zero exit code without starting `sshd` or `nginx`.
2. **Reset (`reset-environment.sh`):** Deletes only managed participant accounts (`bandit-players` members in UID `20000..64999`) and wipes `/srv/bandit/participants`, `/srv/bandit/challenges`, `/tmp`, `/var/tmp`, `/dev/shm`, and `/var/mail`. System users (`root`, `www-data`, `sshd`, `nobody`) and SSH host keys are untouched.
3. **Provision (`create-users.sh`):** Recreates clean `<participant>-<suffix>` accounts starting at UID `20001` with `0700` home directories and restores all initial and per-participant progression passwords via `chpasswd`.
4. **Setup (`run-challenges.sh`):** Re-runs every level's `setup.sh` against the fresh home directories.
5. **Audit (`setup-permissions.sh`):** Enforces `0700` permissions on `/opt/bandit`, `/etc/bandit`, and participant homes, `0711` on `/srv/bandit`, and verifies no managed user has UID `0` or privileged group memberships.

---

## 9. Challenge Development Guide

Follow these steps to add a new level (for example `level-04`) by editing `config/manifest.yaml` and `website/challenges.html`. See [docs/challenge-development.md](docs/challenge-development.md) for the full technical reference.

### Quick Checklist

1. **Create the challenge directory** `challenges/level-04/` containing `challenge.md`, `setup.sh`, and `files/.gitkeep`.
2. **Write `challenges/level-04/challenge.md`** with clearly separated public description, learning objective, expected utilities, and `Instructor-Only Setup Notes` (never put passwords or answers in `challenge.md`).
3. **Write `challenges/level-04/setup.sh`** using the framework variables (`BANDIT_HOME`, `BANDIT_USER`, `BANDIT_PARTICIPANT`, `BANDIT_FILES_DIR`, `BANDIT_NEXT_PASSWORD`). Do **not** run `apt-get` inside `setup.sh`.
4. **Edit `config/manifest.yaml`** to chain the previous final level's `next_level` to `level-04` and add the new level entry:
   ```yaml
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
5. **Edit `website/challenges.html`**:
   - Add `<li><a href="#level-04">Level 4</a></li>` in the `<ul class="sidebar-list js-level-nav">` sidebar (and update Level 3's sidebar text to `Level 3 &rarr; Level 4`).
   - Update `<section id="level-03">` heading/pager link to point forward to `#level-04`.
   - Copy the `<section id="level-04" class="level-panel">` HTML template block (marked with comments inside `website/challenges.html`), fill in the **Level Goal**, **Commands** chips (`commands.html#<cmd>`), and **Helpful Reading Material**. Never include passwords or solutions in HTML.
6. **Configure passwords in `secrets/challenge-passwords.conf`**:
   - Add `level-03.<participant>=<password>` (unlocking `*-l4`) and optionally `level-04.<participant>=<code_or_password>` (or regenerate via `generate-credentials.sh --challenges-only --force`).
7. **Rebuild, recreate, test, and verify reset**:
   ```powershell
   docker compose build
   docker compose up -d --force-recreate
   docker compose logs --tail=30
   ssh student01-l4@127.0.0.1 -p 2220
   docker compose restart
   ```

---

## 10. Troubleshooting

For detailed diagnostics across Docker Desktop, WSL2, initialization aborts, SSH authentication, VirtualBox Bridged networking, Windows Firewall, permissions, and container resets, see [docs/troubleshooting.md](docs/troubleshooting.md).

Quick health check commands:

```powershell
docker compose ps
docker compose logs --tail=40
docker exec bandit-lan supervisorctl status
docker stats --no-stream bandit-lan
```

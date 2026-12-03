# Troubleshooting Guide

## 1. Docker Desktop & WSL2 Issues

- **Docker Desktop fails to start or daemon unreachable (`npipe:////./pipe/dockerDesktopLinuxEngine`)**
  - Open **Docker Desktop** and wait until the bottom-left status indicator turns green (*Engine running*).
  - Verify WSL2 is enabled and updated:
    ```powershell
    wsl --status
    wsl --update
    ```
  - Ensure **Use the WSL 2 based engine** is checked in Docker Desktop **Settings → General**, and Windows containers mode is **not** selected (right-click Docker tray icon → confirm *Switch to Windows containers...* is shown, meaning Linux containers are active).

## 2. Container Initialization Failures

- **Container keeps restarting or SSH/Website are unreachable (`docker compose ps` shows `Restarting`)**
  - View startup errors directly from the initialization pipeline:
    ```powershell
    docker compose logs --tail=50
    ```
  - Common causes:
    - Missing `secrets/initial-credentials.csv` → run `generate-credentials.sh`.
    - Missing `secrets/challenge-passwords.conf` or unedited `CHANGE_ME_*` placeholders → run `generate-credentials.sh --challenges-only` or edit `secrets/challenge-passwords.conf`.
    - Broken YAML syntax or missing `challenge.md`/`setup.sh` in `config/manifest.yaml`.
  - Remember: by design, if `validate-config.sh` or any `setup.sh` fails, `entrypoint.sh` exits non-zero and intentionally refuses to start `sshd` or `nginx`.

## 3. SSH Connection & Authentication Issues

- **`ssh: connect to host <SERVER_IP> port 2220: Connection refused`**
  - Verify the container is running and ports `2220->22` and `3000->80` are published:
    ```powershell
    docker compose ps
    docker exec bandit-lan supervisorctl status
    ```
  - Confirm `-p 2220` is passed to `ssh` (port `22` on Windows host is not used).

- **`Connection timed out` or `No route to host` from Ubuntu VM**
  - Confirm the server PC and student PCs are connected via Ethernet to the same switch/LAN.
  - Check the server's actual LAN IPv4 address (`ipconfig` on Windows) and verify the Ubuntu VM is on the same subnet (`ip -4 addr show`).
  - In VirtualBox, ensure **Network → Adapter 1 → Attached to** is set to **Bridged Adapter** with the wired Ethernet interface selected (not **NAT**).
  - Verify Windows Firewall allows inbound TCP `2220` and `3000` from your LAN subnet (see [README.md](../README.md#windows-firewall-lan-only-rules)).

- **VirtualBox NAT `broken pipe` SSH error**
  - Switch VirtualBox Adapter 1 to **Bridged Adapter** (recommended for LAN gameplay), or add `IPQoS throughput` to `/etc/ssh/ssh_config` inside the Ubuntu VM if temporarily testing over NAT.

- **`Permission denied (password)` when connecting over SSH**
  - Confirm the full level username is used (`student01-l0`, not `student01` and never `root` — root login is disabled).
  - Verify you are using the password for that **specific participant and level** (passwords are unique per student; copying another student's password fails).
  - Note `MaxAuthTries 3`: after 3 wrong tries the connection closes and you must run `ssh` again.

- **`REMOTE HOST IDENTIFICATION HAS CHANGED` warning on Ubuntu VM**
  - Occurs if the Docker image was rebuilt (`docker compose build`), generating new host SSH keys (`ssh-keygen -A`).
  - Clear the old entry in the Ubuntu VM terminal:
    ```bash
    ssh-keygen -R "[<SERVER_IP>]:2220"
    ```

## 4. Website & Challenge Runtime Issues

- **Website unavailable on `http://<SERVER_IP>:3000`**
  - Check Nginx status inside the container and Windows Firewall port `3000`:
    ```powershell
    docker exec bandit-lan supervisorctl status
    curl.exe -sI http://127.0.0.1:3000/
    ```

- **Participant cannot access challenge files or gets `Permission denied`**
  - Each account can access only its own `/srv/bandit/participants/<username>` (`0700`). Verify the student logged into the matching level account (`-l0`, `-l1`, `-l2`, `-l3`).
  - Inspect file ownership/permissions from the host as admin:
    ```powershell
    docker exec bandit-lan ls -la /srv/bandit/participants/student01-l0
    ```

- **Container restart (`docker compose restart`) did not pick up edited challenges or HTML**
  - `docker compose restart` resets runtime state using the image's baked `/opt/bandit/` files.
  - After editing `challenges/`, `config/`, `scripts/`, or `website/`, you **must** rebuild and recreate:
    ```powershell
    docker compose build
    docker compose up -d --force-recreate
    ```

- **Insufficient memory, CPU, or PID exhaustion (`Resource temporarily unavailable`)**
  - Check container live stats and limits:
    ```powershell
    docker stats --no-stream bandit-lan
    ```
  - Default limits are `2g` RAM, `2.0` CPUs, `256` container PIDs, and `64/128` `nproc` per participant (`UID >= 20001`). If running more than 15 simultaneous participants, increase `pids_limit` and `mem_limit` in [docker-compose.yml](../docker-compose.yml) and test concurrency before class.

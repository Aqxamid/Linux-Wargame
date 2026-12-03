# System Architecture

## 1. Overview

**Linux Wargame** runs inside a single `debian:bookworm-slim` Docker container deployed on a Windows 10/11 host via Docker Desktop (WSL2 backend) and Docker Compose. There is no database, no backend API, no per-participant container, and no internet requirement during gameplay.

```text
+-------------------------------------------------------------------+
| Windows 10/11 Server Host (Docker Desktop / WSL2)                 |
|                                                                   |
|  ./secrets/  --(read-only bind)-->  /etc/bandit/secrets/          |
|                                     (inside 0700 /etc/bandit)     |
|                                                                   |
|  +-------------------------------------------------------------+  |
|  | Container: bandit-lan (init: true, mem: 2g, cpus: 2, pids: 256) |
|  |                                                             |  |
|  |  1. /usr/local/bin/bandit-entrypoint.sh                     |  |
|  |       -> sync /opt/bandit/website -> /var/www/bandit        |  |
|  |       -> run /opt/bandit/scripts/initialize.sh              |  |
|  |            a. validate-config.sh                            |  |
|  |            b. reset-environment.sh                          |  |
|  |            c. create-users.sh (UID 20001+, group 20000)     |  |
|  |            d. run-challenges.sh                             |  |
|  |            e. setup-permissions.sh                          |  |
|  |       -> validate sshd -t and nginx -t                      |  |
|  |                                                             |  |
|  |  2. supervisord                                             |  |
|  |       |-- sshd -D -e   (0.0.0.0:22  <- Host TCP 2220)       |  |
|  |       +-- nginx        (0.0.0.0:80  <- Host TCP 3000)       |  |
|  +-------------------------------------------------------------+  |
+-------------------------------------------------------------------+
```

## 2. Filesystem Boundaries

| Path in Container | Owner / Mode | Purpose & Visibility |
|---|---|---|
| `/etc/bandit/` | `root:root` `0700` | Shields `/etc/bandit/secrets` (`./secrets:ro`) even when Windows NTFS reports `0777` inside the mount |
| `/opt/bandit/` | `root:root` `0700` | Immutable baked configuration (`config/`), provisioning scripts (`scripts/`), challenge templates (`challenges/`), and website source (`website/`) — **never readable by participants** |
| `/srv/bandit/` | `root:root` `0711` | Traverse-only parent for runtime state (prevents participants from listing sibling accounts) |
| `/srv/bandit/participants/<user>` | `<user>:<user>` `0700` | Isolated home directory per participant-level account |
| `/srv/bandit/challenges/<level>` | `root:root` `0711` | Optional shared challenge runtime artifacts placed by `setup.sh` |
| `/var/www/bandit/` | `root:www-data` `0755`/`0644` | Public static website served by Nginx (`www-data`) |
| `/tmp`, `/var/tmp` | `root:root` `1777` | Bounded `tmpfs` (`128m` / `64m`) wiped on every startup reset |

## 3. Startup & Reset Lifecycle

Docker container restarts (`docker compose restart`) preserve the container's writable filesystem layer (`/etc/passwd`, `/etc/shadow`, `/srv/bandit`). Therefore, `entrypoint.sh` executes `/opt/bandit/scripts/initialize.sh` synchronously before starting `supervisord`:

1. **`validate-config.sh`**: Validates participant configuration, `config/manifest.yaml` (no path traversal, no cycles, existing scripts/docs), `secrets/initial-credentials.csv`, and `secrets/challenge-passwords.conf`. If validation fails, startup exits non-zero immediately without exposing `sshd` or `nginx`.
2. **`reset-environment.sh`**: Stops any processes owned by managed accounts (`bandit-players` members in UID `20000..64999`), removes only those managed accounts and groups, wipes `/srv/bandit/participants`, `/srv/bandit/challenges`, `/tmp`, `/var/tmp`, `/dev/shm`, and `/var/mail`. System accounts (`root`, `www-data`, `sshd`, `nobody`) are never modified.
3. **`create-users.sh`**: Creates fresh `<participant>-<suffix>` accounts starting at UID `20001` and GID `20001` with supplementary group `bandit-players` (GID `20000`), `0700` home directories, and passwords applied via `chpasswd` over stdin.
4. **`run-challenges.sh`**: Executes each level's `setup.sh` once per participant with scoped `BANDIT_*` environment variables.
5. **`setup-permissions.sh`**: Audits and enforces directory boundaries, `/etc/shadow` (`0640`), and confirms no managed user has UID `0` or privileged group membership (`sudo`, `wheel`, `adm`, `shadow`, `staff`, `www-data`, `operator`).

## 4. Security & Shared-Container Considerations

- **UID Separation for WSL2 `RLIMIT_NPROC`:** Participant UIDs/GIDs start at `20001` (`bandit-players` at `20000`) so they never collide with host/WSL2 UID `1000` when Linux PAM enforces `/etc/security/limits.d/bandit.conf` (`nproc 64/128`, `nofile 256/512`, `fsize 102400`).
- **SSH Restrictions (`docker/sshd_config`):** `PermitRootLogin no`, `PasswordAuthentication yes`, `PubkeyAuthentication no`, `AllowGroups bandit-players`, `MaxAuthTries 3`, `LoginGraceTime 30`, `MaxStartups 30:30:60`, `UseDNS no`, and forwarding disabled (`X11Forwarding`, `AllowAgentForwarding`, `AllowTcpForwarding`, `PermitTunnel`, `PermitUserEnvironment` all `no`).
- **SSH Host Keys:** Generated once during `docker build` (`ssh-keygen -A`) and preserved across restarts so participant VMs do not receive host key mismatch warnings after a container restart.
- **Shared-Kernel Boundary:** All participants share one Linux kernel and container PID limit (`256`). Commands visible in `/proc` mean provisioning scripts never pass passwords as CLI arguments (`chpasswd` reads stdin, and `initialize.sh` completes before `sshd` starts). This platform is intended for a supervised educational LAN, not hostile multi-tenant workloads.

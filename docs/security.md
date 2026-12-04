# Security & Hardened Architecture

Modern hardened Kubernetes environments prioritize workload security and least privilege by enforcing strict runtime constraints. This repository is architected to produce a lean, rootless, hardened Python/FastAPI container image (~55 MB on Alpine Linux) that runs out-of-the-box under restricted security standards without requiring root privileges.

---

## Rootless Multi-Stage Dockerfile Architecture

Building container images inside secure or unprivileged environments (such as rootless Podman/Buildah on developer workstations, or unprivileged Kubernetes CI runners like Tekton or Kaniko) requires that the build process itself does not rely on host `root` privileges or the legacy root-owned Docker daemon socket (`/var/run/docker.sock`).

The [`Dockerfile`](../Dockerfile) employs a 2-stage build pattern engineered for complete rootless build support:

1. **Builder stage (`ghcr.io/astral-sh/uv:0.13-python3.14-alpine`)**: Copies `src/pyproject.toml` and `src/uv.lock` first for optimal layer caching, resolves and installs production dependencies into `/app/.venv` with `uv sync --frozen --no-dev`, and copies application code from `src/`.
2. **Runtime stage (`docker.io/library/alpine:3.25`)**: Installs only runtime `python3` (`3.14`), `libstdc++`, and `curl` without build compilers or `uv`, copies the static AWS Lambda Web Adapter extension to `/opt/extensions/lambda-adapter` (`AWS_LWA_PORT=8000`, dormant outside AWS Lambda) and `/app` (including `.venv`) from the builder stage, configures group 0 ownership/permissions, and switches to non-root `USER 1031`.

Key rootless build properties:
- **No Host Root Required**: Builds execute cleanly under unprivileged user namespaces without `sudo` or privileged container builders.
- **User Namespace Friendly Permissions**: Layer modifications rely on `chgrp -R 0 /app` and `chmod -R g+rwX /app`, mapping cleanly into subordinate UID/GID ranges (`/etc/subuid` and `/etc/subgid`).
- **Unprivileged Local Build**: Run `mise run build` (`podman buildx build --platform linux/amd64 -t ghcr.io/joeckr/python:test . --load`) or `mise run compose` locally without root escalation.

---

## Hardened Container Standards (Kubernetes PSS `restricted`)

Under the Kubernetes **Pod Security Admission (PSA)** `restricted` profile and modern hardened container runtimes:

- **Must Run As Non-Root**: The pod specification sets `securityContext.runAsNonRoot: true` with a dedicated non-root UID (`USER 1031` in the `Dockerfile`, or any dynamically assigned non-root UID). Containers cannot execute as UID 0.
- **Arbitrary Dynamic UIDs (GID 0)**: Workload environments may assign dynamic arbitrary non-root UIDs. `/app` and its embedded `.venv` are configured with group 0 permissions (`chgrp -R 0 /app` and `chmod -R g+rwX /app`) so any non-root UID in group 0 can read and execute the application.
- **Read-Only Root Filesystem**: The Helm chart enforces `readOnlyRootFilesystem: true` with a writable `emptyDir` volume mounted at `/tmp` for temporary files (keeping `/app` and `.venv` unmasked and immutable; Python gracefully skips `.pyc` writes on read-only filesystems).
- **Drop All Capabilities**: The container specification explicitly drops all Linux capabilities (`capabilities.drop: ["ALL"]`).
- **Disallow Privilege Escalation**: Pods enforce `securityContext.allowPrivilegeEscalation: false` to prevent child processes from acquiring additional privileges.
- **RuntimeDefault Seccomp**: Workloads enforce `seccompProfile: { type: RuntimeDefault }` to restrict syscalls to safe defaults.
- **Credential Protection**: Hardened with `automountServiceAccountToken: false` to avoid leaking Kubernetes API tokens to application containers unless explicitly needed.
- **Unprivileged Ports**: Containers listen on non-privileged ports (> 1024): `8000` in `Dockerfile`/`compose.yml` (`fastapi run main.py --port 8000 --proxy-headers`) and configurable via `app.port` in Helm.

### Compliance Matrix

| Security Dimension | Restricted Standard Requirement | Implementation in This Repo |
|---|---|---|
| **Build Execution** | Unprivileged / rootless builder compatible | Multi-stage `uv` + Alpine build via rootless Podman/Buildah (`mise run build`) |
| **User ID** | Non-root UID (`runAsNonRoot: true`) / dynamic UID | `USER 1031` in `Dockerfile` + `runAsNonRoot: true` in Helm (`deploy/helm/`) |
| **Group Permissions** | GID 0 (`root` group) with `g+rwX` | `chgrp -R 0 /app` & `chmod -R g+rwX /app` on runtime paths |
| **Root Filesystem** | Read-only (`readOnlyRootFilesystem: true`) | `readOnlyRootFilesystem: true` with `emptyDir` at `/tmp` |
| **Capabilities** | Must drop `ALL` capabilities | `capabilities.drop: ["ALL"]` in Helm chart |
| **Privilege Escalation** | Prohibited (`allowPrivilegeEscalation: false`) | Configured in Helm `securityContext` |
| **Seccomp Profile** | `RuntimeDefault` or `Localhost` | `seccompProfile: { type: RuntimeDefault }` |
| **Service Account Token** | Disabled unless required | `automountServiceAccountToken: false` in pod spec |
| **Port Binding** | Unprivileged (> 1024) | Listens on port `8000` (Compose, Helm, and AWS Lambda Web Adapter) |

---

## Local Environment & Podman Setup

To ensure containerized applications and Helm charts tested locally run cleanly when deployed to hardened Kubernetes environments, this repository is designed to be used alongside the Podman configuration in [joeckr/dotfiles](https://github.com/joeckr/dotfiles).

The dotfiles repository provides a centralized [`containers.conf`](https://github.com/joeckr/dotfiles/blob/main/containers/containers.conf) (deployed to `~/.config/containers/containers.conf`) that configures Podman to enforce rootless and hardened container runtime restrictions in testing:

| Security Rule | Podman Configuration | Description |
|---|---|---|
| **Random UID (`MustRunAsRange`)** | `userns = "auto"` | Allocates dynamic subordinate UID/GID ranges from `/etc/subuid` and `/etc/subgid`. Containers run unprivileged without mapping host root. |
| **Drop Capabilities** | `default_capabilities = ["NET_BIND_SERVICE"]` | Drops standard root capabilities (`CHOWN`, `DAC_OVERRIDE`, `FOWNER`, `SETUID`, `SETGID`, `SYS_CHROOT`, etc.) and permits only `NET_BIND_SERVICE`. |
| **Disallow Privileged** | `privileged = false` | Disallows privileged container execution by default. |
| **Seccomp Profile** | `seccomp_profile = "/usr/share/containers/seccomp.json"` | Enforces the runtime default seccomp profile (`RuntimeDefault`). |
| **Namespace Isolation** | `cgroupns`, `ipcns`, `pidns`, `utsns = "private"` | Enforces private container namespaces (host namespaces are forbidden in restricted profiles). |

### macOS Podman Machine Integration

On macOS, the dotfiles installer script (`brew/podman.sh`) automates the machine lifecycle:

1. Deploys `containers/containers.conf` to `~/.config/containers/containers.conf` on the host.
2. Initializing `podman machine init` automatically mounts `~/.config/containers` into `/etc/containers` inside the Fedora CoreOS VM.
3. Automatically symlinks `/etc/containers/containers.conf` to the VM user's config (`~core/.config/containers/containers.conf`) and restarts the Podman API service so all container executions immediately enforce these constraints.

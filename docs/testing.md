# Testing & Validation Process

This repository supports fast local Python iteration via [`uv`](https://github.com/astral-sh/uv) and a 3-tier container/Kubernetes validation process, alongside automated Trivy image and IaC configuration scans.

```text
┌─────────────────────────┐     ┌─────────────────────────┐     ┌─────────────────────────┐
│ Tier 1: Local Test      │ ──> │ Tier 2: Podman Play     │ ──> │ Tier 3: K8s Cluster     │
│ Verify non-root & app   │     │ Validate K8s manifests  │     │ Live Helm verification  │
│ (compose.yml)           │     │ (podman play kube)      │     │ (helm install)          │
└─────────────────────────┘     └─────────────────────────┘     └─────────────────────────┘
```

---

## Local Python Development (`uv`)

For rapid iteration outside a container, run FastAPI directly from `src/` using `uv`:

```sh
cd src

# Install dependencies into local .venv
uv sync

# Start FastAPI development server with auto-reload
uv run fastapi dev
```

The application will be available at `http://localhost:8000` (interactive OpenAPI docs at `http://localhost:8000/docs`).

---

## Tier 1: Local Container Validation (`compose.yml`)

The [`compose.yml`](../compose.yml) configuration builds and runs the multi-stage [`Dockerfile`](../Dockerfile) containing the adaptations required for rootless, hardened container execution:

```sh
# Build and start the container
mise run compose
# or: podman compose up -d --build

# View container logs
mise run logs
# or: podman compose logs -f

# Verify connectivity
curl http://localhost:8000

# Stop compose stack
mise run down
# or: podman compose down
```

**What this verifies:**
- Rootless multi-stage image build (`uv` builder + Alpine runtime) without host root privileges.
- Non-root user execution (`USER 1031`).
- Root group ownership (`chgrp -R 0 /app`) and group read/write permissions (`chmod -R g+rwX /app`).
- Unprivileged port binding (`8000`).
- FastAPI server initialization (`--proxy-headers`) and healthy HTTP response.

---

## Tier 2: Local Kubernetes Manifest Testing (`mise run play`)

Before deploying to an actual Kubernetes cluster, test the rendered Kubernetes manifests locally using Podman's built-in `play kube` feature:

```sh
# Render templates and play Kubernetes manifests locally
mise run play

# Teardown the played pod and resources
mise run play-d
```

**How `mise run play` works:**
1. Triggers the dependent task `mise run helm-t`, which executes:
   ```sh
   helm dependency build deploy/helm/
   helm template test deploy/helm/ > rendered.yaml
   ```
2. Executes `podman play kube rendered.yaml --publish-all`, which:
   - Reads the multi-document Kubernetes YAML (`Service`, `Deployment`).
   - Creates a local Podman pod matching the Kubernetes `Deployment` specification.
   - Applies the pod's `securityContext` (`runAsNonRoot: true`, `readOnlyRootFilesystem: true`, capabilities drop, seccomp profile).
   - Mounts the writable `emptyDir` volume at `/tmp`.
   - Exposes the configured container port (`8080`).

**Inspecting the local play deployment:**
```sh
# View running pods created by play kube
podman pod ps

# View container status within the pod
podman ps --filter "pod=oci-python"

# Verify the service responds
curl http://localhost:8080

# Check container logs within the pod
podman logs -f oci-python-pod-oci-python
```

**Teardown:**
```sh
mise run play-d
# or: podman play kube rendered.yaml --down
```

---

## Tier 3: Cluster Deployment & Testing on Kubernetes (`mise run helm-i`)

The final phase validates the workload on a live Kubernetes cluster, testing real-world Pod Security Admission (PSA) enforcement, network policies, and service routing.

### 1. Cluster Prerequisites & Configuration

Ensure your `kubectl` context points to your Kubernetes cluster:
```sh
kubectl config current-context
```

Ensure the container image is accessible to your cluster nodes (e.g., built and pushed to GitHub Container Registry `ghcr.io` or your local registry):
```sh
# Build image locally with target tag
mise run build
```

### 2. Linting & Template Validation

```sh
# Lint the chart for syntax and formatting errors
mise run helm-l

# Inspect the rendered manifests before installation
mise run helm-t
cat rendered.yaml
```

### 3. Deploying to the Cluster

Install the Helm chart release:
```sh
mise run helm-i
# or: helm install test deploy/helm/
```

### 4. Verifying PSS Compliance & Health

Check the pod status and verify that Kubernetes Pod Security Admission (PSA) allowed the pod to run:

```sh
# Check pod deployment status
kubectl get pods -l app=oci-python

# Inspect pod details and events for security policy rejections
kubectl describe pod -l app=oci-python
```

> [!TIP]
> If your namespace enforces the `restricted` Pod Security Standard and there are non-compliant settings (such as missing `runAsNonRoot` or un-dropped capabilities), `kubectl describe pod` will show warning events from the `pod-security` admission controller.

Check the application logs:
```sh
kubectl logs -l app=oci-python -f
```

Verify network access via port-forwarding:
```sh
kubectl port-forward svc/template-service 8080:8080
# In another terminal:
curl http://localhost:8080
```

### 5. Uninstalling from the Cluster

When testing is complete, clean up the release:
```sh
mise run helm-u
# or: helm uninstall test
```

---

## Security & Image Scanning

Run Trivy scans locally before opening a pull request:

```sh
# Build the local test image and scan it for CVEs
mise run trivy-i

# Scan deploy/ manifests for IaC/Kubernetes misconfigurations (CRITICAL/HIGH)
mise run trivy-config

# Scan the repository filesystem for vulnerabilities and secrets
mise run trivy-fs

# Run all pre-commit linters and security hooks
mise run hk
```

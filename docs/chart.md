# OCI Image & Reference Helm Chart Usage

This repository publishes the hardened **OCI container image** to GitHub Container Registry (GHCR) on every semantic release:

- **Container image**: `ghcr.io/joeckr/python:<version>` (and `:latest`)

The accompanying Helm chart in [`deploy/helm/`](../deploy/helm/) is maintained as a **reference chart only** — CI validates packaging with `dry-run: true` in both `test_release.yml` and `release.yml` and does not publish the chart to GHCR. It includes PSS `restricted` defaults, configurable HTTP `livenessProbe` and `readinessProbe` checks on `/` (port `8000`), and `secret.existingSecret` wiring.

---

## Local Helm Installation (Reference)

Install or render the reference chart from a local clone:

```sh
mise run helm-i
# or: helm install test deploy/helm/
```

Downstream `lab-*` repositories should reference the hardened OCI image (`ghcr.io/joeckr/python:<version>`) directly inside their own Helm charts and copy/adapt patterns from [`deploy/helm/`](../deploy/helm/).

---

## Secret Wiring (`secret.create` vs. `secret.existingSecret`)

The chart supports two secret injection patterns via `envFrom` on the Deployment container:

1. **Externally managed secrets (recommended for production / `lab-*` repos)**:
   Leave `secret.create: false` and point `secret.existingSecret` at a Kubernetes `Secret` created externally (for example, by External Secrets Operator or manual `kubectl create secret`):

   ```yaml
   secret:
     create: false
     existingSecret: "oci-python-external-secret"
   ```

2. **Chart-managed secrets (convenient for local testing)**:
   Set `secret.create: true` with `secret.existingSecret: ""` and provide key-value pairs under `secret.data`. The Deployment automatically annotates pods with a `checksum/secret` hash so updates roll pods automatically:

   ```yaml
   secret:
     create: true
     existingSecret: ""
     data:
       API_KEY: "example-value"
   ```

---

## Key Configuration Values

See [`deploy/helm/values.yaml`](../deploy/helm/values.yaml) for the complete list of defaults:

| Value | Default | Description |
|---|---|---|
| `app.image` | `ghcr.io/joeckr/python` | Container image repository |
| `app.tag` | `""` (defaults to `.Chart.AppVersion`) | Image tag override |
| `app.port` | `8080` | Unprivileged container port exposed in the Deployment spec |
| `app.env` | `"dev"` | `ENV` environment variable passed to the container |
| `app.resources.limits` | `250m` CPU / `256Mi` memory | Container resource limits |
| `app.securityContext.readOnlyRootFilesystem` | `true` | Enforces read-only root filesystem (writable `emptyDir` mounted at `/tmp`) |
| `app.podSecurityContext.fsGroup` | `1031` | Ensures mounted volumes are writable by the non-root user |
| `service.name` | `template-service` | Kubernetes Service name |
| `service.type` | `NodePort` | Kubernetes Service type (`ClusterIP`, `NodePort`, etc.) |
| `service.port` | `8080` | Service port forwarding to `app.port` |
| `secret.create` | `false` | Create a chart-managed `Opaque` Secret from `secret.data` |
| `secret.existingSecret` | `""` | Name of a pre-existing Secret to inject via `envFrom` |

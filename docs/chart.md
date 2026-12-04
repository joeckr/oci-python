# OCI Image & Helm Chart Usage

This repository publishes two versioned OCI artifacts to GitHub Container Registry (GHCR) on every semantic release:

- **Container image**: `ghcr.io/joeckr/python:<version>` (and `:latest`)
- **Helm chart**: `oci://ghcr.io/joeckr/charts/oci-python` (packaged from [`deploy/helm/`](../deploy/helm/))

Both artifacts are designed to be deployed directly on Kubernetes or consumed as reusable building blocks in downstream `lab-*` repositories.

---

## Direct Helm Installation

Install the published chart directly from GHCR or from a local clone:

```sh
# Install from GHCR OCI registry
helm install oci-python oci://ghcr.io/joeckr/charts/oci-python

# Or install from the local checkout
mise run helm-i
# or: helm install test deploy/helm/
```

---

## Consuming as a Subchart in `lab-*` Repositories

To deploy this workload from a downstream `lab-*` repository while keeping environment-specific values, Ingress rules, and secrets in the lab repo, declare `oci-python` as a dependency in your lab chart's `deploy/helm/Chart.yaml`:

```yaml
apiVersion: v2
name: lab-python-api
description: Lab deployment using the hardened oci-python chart
type: application
version: 0.1.0
appVersion: "0.3.2"

dependencies:
  - name: oci-python
    version: "0.3.2"
    repository: "oci://ghcr.io/joeckr/charts"
```

Run `helm dependency build deploy/helm/` (or `mise run helm-d`), then override values under the `oci-python:` key in your lab repository's `values.yaml`:

```yaml
oci-python:
  app:
    env: "lab"
    replicaCount: 1
  service:
    type: ClusterIP
    port: 8080
  secret:
    create: false
    existingSecret: "python-api-secrets"
```

Alternatively, a `lab-*` repository can reference only the hardened OCI image (`ghcr.io/joeckr/python:<version>`) directly inside its own Helm chart.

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

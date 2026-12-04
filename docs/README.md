# Documentation

Detailed documentation for this Python / FastAPI OCI image and Helm chart lives in this directory, keeping the root [`README.md`](../README.md) focused on a high-level overview and quick start.

## Contents

- [OCI Image & Helm Chart Usage](chart.md) — Consuming the published GHCR image and Helm chart (`deploy/helm/`) directly or as a subchart in `lab-*` repositories, secret wiring (`existingSecret`), and key configuration values.
- [Security & Hardened Architecture](security.md) — Multi-stage rootless `uv` + Alpine Dockerfile architecture, arbitrary UID / GID 0 permissions, Kubernetes Pod Security Standards (`restricted`) compliance matrix, and hardened Podman setup.
- [Testing & Validation](testing.md) — Local Python development with `uv`, 3-tier container/Kubernetes validation (`compose.yml`, `podman play kube`, live `helm install`), and Trivy image/config scanning.

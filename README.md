# holding-the-bar

Local IRSA on kind: LocalStack (IAM/STS/S3) + Terraform + ArgoCD + Gitea, with
the EKS Pod Identity Webhook injecting creds into pods. The only host
prerequisite is **Docker**.

## Layout
```
docker-compose.yml  localstack + nginx-OIDC + tools sidecar on irsa-net
tools/              tooling image (kind/kubectl/helm/terraform) + entrypoint
localstack/         nginx config, JWKS extractor
infrastructure/     terraform (OIDC provider, IAM roles, S3 bucket)
cluster/            kind config, bootstrap (webhook + argocd + gitea)
application/        sample apps — pipeline: node (http) → SQS → go → S3 → python → /output
```

## Run it
```sh
make             # builds tools image, brings up the stack, prints creds when ready
make apps        # build + kind-load sample images (you write the manifests)
make down        # tear down
```
Blocks until `.ready` appears (~3-5 min first run). Tail with `make logs`.

## Access

| What        | URL                          | Creds                            |
|-------------|------------------------------|----------------------------------|
| ArgoCD      | https://localhost:30080      | `admin` / see `.ready`           |
| Gitea       | http://localhost:30030       | `gitea_admin` / `gitea_admin_pw` |
| LocalStack  | http://localhost:4566        | `test` / `test`                  |

CLI access (kubectl/helm/terraform) goes through the tools container:
```sh
make sh                                       # interactive shell
docker compose exec tools kubectl get pods -A
docker compose exec tools terraform -chdir=infrastructure plan
```

In-cluster Gitea URL for ArgoCD `repoURL`: `http://gitea-http.gitea.svc.cluster.local:3000`.

## The exercise

You're given three apps and the IRSA plumbing. **Your job:** wire them together
with Terraform (queues, buckets, IAM roles + policies) and Kubernetes
manifests (ServiceAccounts, Deployments, Service, PVC) so the pipeline runs.

```
POST /jobs                  ┌─────────┐         ┌──────┐         ┌────────┐         ┌─────────┐
─────────────────▶  node ──▶│SQS jobs │──▶  go ─▶│  S3  │──▶python ──▶ │/output  │
                            └─────────┘         └──────┘         └────────┘         │  (PVC)  │
                                                                                    └─────────┘
```

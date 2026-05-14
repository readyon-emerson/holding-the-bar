### Guidance for AI coding agents working in this repo.

This is an interview scaffold: kind + LocalStack + Terraform + ArgoCD + Gitea, with IRSA wired end-to-end. You'll mostly be asked to help the candidate solve the wiring exercise. The bootstrap is already in place — don't re-architect it.

## How to do common tasks

### Deploy a new Kubernetes manifest
Drop the YAML in `cluster/argocd/`, commit, push. ArgoCD reconciles in ~10s.
```sh
cd cluster/argocd
# add or edit YAML
git add . && git commit -m "..." && git push
```
Anything you put here is applied by the `root` Application.

### Add Terraform resources
Write `.tf` files in `infrastructure/`. Apply from the tools container:
```sh
docker compose exec tools terraform -chdir=infrastructure apply -auto-approve
```
Use the pre-defined variables — don't redefine them:
- `var.oidc_issuer_url`   = `http://oidc.irsa.local/`
- `var.oidc_provider_arn` = `arn:aws:iam::000000000000:oidc-provider/oidc.irsa.local`
- `var.namespace`         = `default`
- `var.apps`              = `["node", "go", "python"]`

The OIDC provider is already registered in LocalStack — just reference its ARN.

### Write an IRSA trust policy
```hcl
data "aws_iam_policy_document" "trust_node" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "oidc.irsa.local:sub"
      values   = ["system:serviceaccount:default:node-sa"]
    }
    condition {
      test     = "StringEquals"
      variable = "oidc.irsa.local:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}
```

### Write a Deployment that uses IRSA
The ServiceAccount must carry `eks.amazonaws.com/role-arn`. The pod-identity-webhook injects creds on pod create:
```yaml
apiVersion: v1
kind: ServiceAccount
metadata:
  name: node-sa
  namespace: default
  annotations:
    eks.amazonaws.com/role-arn: arn:aws:iam::000000000000:role/node-app-role
```
Set `serviceAccountName: node-sa` on the Pod spec. Apps already read `AWS_ENDPOINT_URL` and default to `http://localstack:4566`.

### Rebuild a sample app
```sh
make apps   # docker build + kind load for all three
```
Then bounce the relevant Deployment to pick up the new image.

### Run kubectl / helm / awscli
All of these live in the tools sidecar — don't ask the user to install them:
```sh
docker compose exec tools kubectl get pods -A
docker compose exec tools helm list -A
docker compose exec -e AWS_REGION=us-east-1 -e AWS_ACCESS_KEY_ID=test -e AWS_SECRET_ACCESS_KEY=test \
  tools aws --endpoint-url=http://localstack:4566 iam list-roles
```

## Project-specific values

| What                | Value                                                       |
|---------------------|-------------------------------------------------------------|
| AWS endpoint (in-cluster) | `http://localstack:4566`                              |
| AWS endpoint (host) | `http://localhost:4566`                                     |
| AWS region          | `us-east-1`                                                 |
| AWS creds           | `test` / `test`                                             |
| AWS account         | `000000000000`                                              |
| OIDC issuer URL     | `http://oidc.irsa.local/`                                   |
| OIDC provider ARN   | `arn:aws:iam::000000000000:oidc-provider/oidc.irsa.local`   |
| SA naming           | `<app>-sa` in `default` namespace                           |
| Role naming         | `<app>-app-role` (convention, not enforced)                 |

## Don't do

- **Don't switch OIDC issuer to HTTPS** — that breaks the existing JWKS/discovery plumbing.
- **Don't add `service-account-jwks-uri`** to the kind apiserver flags — apiserver rejects it when issuer is HTTP and the cluster fails to come up.
- **Don't use `kubectl get --raw /openid/v1/jwks`** — that endpoint is disabled when issuer is HTTP. JWKS is built from `sa.pub` in `extract-jwks.sh`.
- **Don't declare `aws_iam_openid_connect_provider` in Terraform** — the AWS provider rejects HTTP URLs. The provider is already registered by the bootstrap.
- **Don't use `localhost:4566` in Terraform** — from inside the tools container, that's the tools container itself. Use `localstack:4566`.
- **Don't add k8s manifests to `application/*/`** — those folders hold code + Dockerfile only. Manifests go in `cluster/argocd/`.
- **Don't gitignore `cluster/argocd/`** — only `cluster/argocd/.git/` is gitignored.

## Verifying your work

- ArgoCD UI: https://localhost:30080 — `admin` / password in `.ready`. Shows sync state for every Application.
- Gitea UI:  http://localhost:30030 — confirms pushes actually landed in the repo.
- App logs: `docker compose exec tools kubectl logs -l app=<name> -f`.
- IRSA-not-working signature in app logs: `arn=...:user/test` instead of `:assumed-role/...`. Means the pod-identity-webhook didn't inject. Check the SA annotation and that `pod-identity-webhook` is Running in `kube-system`. Pods must be created *after* the annotated SA exists — the webhook only fires on pod create.

## When you're stuck

- Bootstrap progress: `docker compose logs tools`.
- Full reset: `make down && make` (wipes kind + LocalStack data).
- After editing `localstack/tools/*`: `docker rm -f tools && make` to force a tools-image rebuild.

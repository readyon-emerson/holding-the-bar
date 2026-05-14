#!/usr/bin/env bash
# Runs inside the tools container. Orchestrates the whole stack:
# kind cluster -> JWKS -> webhook + argocd + gitea -> terraform.
set -euo pipefail

CLUSTER="${CLUSTER:-irsa-local}"
READY_FILE="/workspace/.ready"
rm -f "${READY_FILE}"

echo "==> waiting for localstack"
until curl -sf http://localstack:4566/_localstack/health >/dev/null; do sleep 1; done

if kind get clusters | grep -qx "${CLUSTER}"; then
  echo "==> cluster ${CLUSTER} already exists, reusing"
else
  echo "==> creating kind cluster"
  kind create cluster --name "${CLUSTER}" --config cluster/kind-config.yaml --kubeconfig "${KUBECONFIG}"
fi

# kind writes a kubeconfig with 127.0.0.1:<random> — that's the host port, not
# reachable from this container. Replace it with the in-network form so kubectl
# (and helm/argocd/etc) can hit the apiserver via the irsa-net DNS name.
kind get kubeconfig --internal --name "${CLUSTER}" > "${KUBECONFIG}"

echo "==> extracting JWKS into nginx"
./localstack/scripts/extract-jwks.sh

echo "==> installing webhook + argocd + gitea + coredns patch"
./cluster/bootstrap.sh

echo "==> registering OIDC provider in LocalStack"
AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_REGION=us-east-1 \
  aws --endpoint-url=http://localstack:4566 iam create-open-id-connect-provider \
    --url http://oidc.irsa.local/ \
    --client-id-list sts.amazonaws.com \
    --thumbprint-list 0000000000000000000000000000000000000000 \
    2>/dev/null || echo "(already exists)"

echo "==> terraform apply"
( cd infrastructure && terraform init -input=false && terraform apply -auto-approve -input=false )

ARGO_PW=$(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)

cat > "${READY_FILE}" <<EOF
✅ stack ready

ArgoCD:     http://localhost:30081    admin / ${ARGO_PW}
Gitea:      http://localhost:30030    gitea_admin / gitea_admin_pw
  apps repo: http://localhost:30030/gitea_admin/apps.git
  (pre-registered with ArgoCD as the 'gitea-apps-repo' Secret)
LocalStack: http://localhost:4566     test / test

kubectl:    docker compose exec tools kubectl get pods -A
shell:      docker compose exec tools bash
EOF

cat "${READY_FILE}"
echo
echo "(this container stays alive for kubectl/helm/terraform access)"
exec tail -f /dev/null

#!/usr/bin/env bash
# Install pod-identity-webhook + ArgoCD + Gitea into an already-running kind
# cluster. Assumes kubectl context points at the irsa-local cluster.
set -euo pipefail

echo "==> installing cert-manager (required by pod-identity-webhook chart)"
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.15.3/cert-manager.yaml
kubectl -n cert-manager rollout status deploy/cert-manager-webhook --timeout=180s
kubectl -n cert-manager rollout status deploy/cert-manager --timeout=180s
kubectl -n cert-manager rollout status deploy/cert-manager-cainjector --timeout=180s

echo "==> installing AWS pod-identity-webhook"
helm repo add jkroepke https://jkroepke.github.io/helm-charts/ >/dev/null 2>&1 || true
helm repo update jkroepke >/dev/null
helm upgrade --install pod-identity-webhook jkroepke/amazon-eks-pod-identity-webhook \
  --namespace kube-system \
  --set config.defaultAudience=sts.amazonaws.com \
  --wait

echo "==> installing ArgoCD"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
kubectl -n argocd rollout status deploy/argocd-server --timeout=180s
kubectl -n argocd patch svc argocd-server --type=merge -p '{
  "spec": {
    "type": "NodePort",
    "ports": [
      {"name":"http","port":80,"targetPort":8080,"nodePort":30081},
      {"name":"https","port":443,"targetPort":8080,"nodePort":30080}
    ]
  }
}'

echo "==> installing Gitea (NodePort 30030)"
helm repo add gitea-charts https://dl.gitea.com/charts/ >/dev/null 2>&1 || true
helm repo update gitea-charts >/dev/null
helm upgrade --install gitea gitea-charts/gitea \
  --namespace gitea --create-namespace \
  --set gitea.admin.username=gitea_admin \
  --set gitea.admin.password=gitea_admin_pw \
  --set service.http.type=NodePort \
  --set service.http.nodePort=30030 \
  --set postgresql-ha.enabled=false --set postgresql.enabled=true \
  --set redis-cluster.enabled=false --set valkey-cluster.enabled=false --set valkey.enabled=true \
  --wait

echo "==> wiring Gitea apps repo + ArgoCD repo credentials"
GITEA_NODEPORT="http://irsa-local-control-plane:30030"

# wait for Gitea to be answering API calls (helm --wait covers pod readiness,
# not the gitea webserver coming up after that)
for i in $(seq 1 60); do
  curl -sf -o /dev/null "${GITEA_NODEPORT}/api/v1/version" && break
  sleep 2
done

# pre-create the apps repo (idempotent — Gitea returns 409 if it exists)
curl -sS -o /dev/null -X POST "${GITEA_NODEPORT}/api/v1/user/repos" \
  -u gitea_admin:gitea_admin_pw \
  -H "Content-Type: application/json" \
  -d '{"name":"apps","auto_init":true,"default_branch":"main","description":"interview manifests, watched by ArgoCD"}' || true

# register that repo with ArgoCD so it can authenticate and pull
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Secret
metadata:
  name: gitea-apps-repo
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: repository
stringData:
  type: git
  url: http://gitea-http.gitea.svc.cluster.local:3000/gitea_admin/apps.git
  username: gitea_admin
  password: gitea_admin_pw
EOF

# Tighten ArgoCD's reconcile interval to 10s + run server in insecure mode so HTTP works
kubectl -n argocd patch configmap argocd-cm --type=merge -p '{"data":{"timeout.reconciliation":"10s"}}'
kubectl -n argocd patch configmap argocd-cmd-params-cm --type=merge -p '{"data":{"server.insecure":"true"}}'
kubectl -n argocd rollout restart deploy/argocd-repo-server deploy/argocd-server >/dev/null

# Ensure cluster/argocd/ is a git checkout and Gitea mirrors the local state.
# This is idempotent: re-runs on every boot to re-seed a freshly-recreated Gitea.
APPS_DIR=/workspace/cluster/argocd
INTERNAL_URL="http://gitea_admin:gitea_admin_pw@irsa-local-control-plane:30030/gitea_admin/apps.git"
HOST_URL="http://gitea_admin:gitea_admin_pw@localhost:30030/gitea_admin/apps.git"

echo "==> syncing cluster/argocd → Gitea"
(
  cd "${APPS_DIR}"
  git init -q -b main
  git config user.email "candidate@local"
  git config user.name "candidate"
  # Reset origin to internal URL for the push (host URL doesn't resolve here)
  git remote remove origin 2>/dev/null || true
  git remote add origin "${INTERNAL_URL}"
  git add -A
  git diff --cached --quiet || git commit -qm "boot: sync cluster/argocd"
  # Force push so a freshly-recreated Gitea repo gets seeded with current local state
  git push -qfu origin main
  # Rewrite saved remote to host-perspective so the candidate can `git push` from the host
  git remote set-url origin "${HOST_URL}"
)

# Bootstrap-apply the root Application from the repo file itself; after this
# Argo also discovers it via the Gitea sync and takes over management.
kubectl apply -f /workspace/cluster/argocd/root-app.yaml

echo "==> patching apps so they reach LocalStack STS by hostname"
# Apps inside the cluster need to resolve 'localstack' — add a hostAlias-friendly
# coredns entry pointing at the docker network IP.
LS_IP=$(docker inspect localstack -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')
OIDC_IP=$(docker inspect oidc -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')
kubectl -n kube-system get configmap coredns -o yaml | \
  sed "/^    forward \. \/etc\/resolv\.conf/i\\
    hosts {\\
        ${LS_IP} localstack\\
        ${OIDC_IP} oidc.irsa.local\\
        fallthrough\\
    }" | kubectl apply -f -
kubectl -n kube-system rollout restart deploy/coredns

echo "==> bootstrap complete"

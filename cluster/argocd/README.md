Everything in this folder gets mirrored to the Gitea `apps` repo on `make` and
`make sync`. ArgoCD's `root` Application watches that repo (path `.`, recursive)
and applies everything.

Drop your k8s manifests + Application CRs here.

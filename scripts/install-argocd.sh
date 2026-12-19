#!/usr/bin/env bash
# Installe Argo CD puis l'application racine : à partir de là, tout vient du dépôt Git.
set -euo pipefail
ARGOCD_VERSION=${ARGOCD_VERSION:-v3.6.4}
cd "$(dirname "$0")/.."

kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side --force-conflicts \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/install.yaml"
kubectl -n argocd patch configmap argocd-cm --type merge --patch-file k8s/bootstrap/argocd-cm-patch.yaml
kubectl -n argocd rollout status deploy/argocd-server --timeout=300s

# Dépôt privé : donner à Argo CD un jeton GitHub en lecture seule (fine-grained token,
# permission « Contents: Read-only » sur digital-daily-infra). Inutile si le dépôt est public.
if [ -n "${GITHUB_READ_TOKEN:-}" ]; then
  kubectl -n argocd create secret generic github-toiwilou \
    --from-literal=type=git \
    --from-literal=url=https://github.com/toiwilou \
    --from-literal=username=git \
    --from-literal=password="$GITHUB_READ_TOKEN" --dry-run=client -o yaml \
    | kubectl label --local -f - argocd.argoproj.io/secret-type=repo-creds -o yaml \
    | kubectl apply -f -
fi

kubectl apply -f k8s/bootstrap/root.yaml
echo
echo "Mot de passe initial de l'interface Argo CD (utilisateur admin) :"
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
echo "Interface : kubectl -n argocd port-forward svc/argocd-server 8443:443  puis https://localhost:8443"

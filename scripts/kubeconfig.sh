#!/usr/bin/env bash
# Récupère l'accès au cluster et ouvre un tunnel sécurisé (IAP) vers l'API Kubernetes.
# L'API n'est jamais exposée sur Internet : laissez ce terminal ouvert pendant que vous utilisez kubectl.
set -euo pipefail
VM=${VM:-digital-daily-k3s}
ZONE=${ZONE:-europe-west1-b}
mkdir -p ~/.kube
gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap --command "sudo cat /etc/rancher/k3s/k3s.yaml" > ~/.kube/digital-daily.yaml
sed -i 's/127.0.0.1:6443/127.0.0.1:16443/' ~/.kube/digital-daily.yaml
chmod 600 ~/.kube/digital-daily.yaml
echo "Dans un autre terminal : export KUBECONFIG=~/.kube/digital-daily.yaml && kubectl get nodes"
echo "Tunnel ouvert (Ctrl+C pour fermer)…"
gcloud compute ssh "$VM" --zone "$ZONE" --tunnel-through-iap -- -N -L 16443:127.0.0.1:6443

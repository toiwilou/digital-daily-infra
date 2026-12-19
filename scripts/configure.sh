#!/usr/bin/env bash
# Remplace les valeurs génériques des manifestes par celles de votre projet.
# Usage : ./scripts/configure.sh <PROJECT_ID> <email> [région]
set -euo pipefail
PROJECT_ID=${1:?ID du projet GCP manquant}
EMAIL=${2:?e-mail manquant (certificats, contact, admin)}
REGION=${3:-europe-west1}
cd "$(dirname "$0")/.."

grep -rl --include='*.yaml' -e PROJECT_ID -e 'REGION-docker' -e CONTACT_EMAIL k8s | while read -r f; do
  sed -i "s/PROJECT_ID/$PROJECT_ID/g; s/REGION-docker/$REGION-docker/g; s/CONTACT_EMAIL/$EMAIL/g" "$f"
  echo "  $f"
done
sed "s/digital-daily-ht/$PROJECT_ID/; s/europe-west1\"/$REGION\"/; s/europe-west1-b/$REGION-b/" terraform/terraform.tfvars.example > terraform/terraform.tfvars
echo "terraform/terraform.tfvars créé. Vérifiez puis committez les manifestes."

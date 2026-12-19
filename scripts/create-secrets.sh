#!/usr/bin/env bash
# Remplit les secrets dans Secret Manager (Terraform n'a créé que les contenants vides).
# Les valeurs ne passent ni par Git, ni par Terraform, ni par l'historique du shell.
set -euo pipefail
PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
echo "Projet : $PROJECT_ID"

add() { # nom valeur
  printf '%s' "$2" | gcloud secrets versions add "$1" --data-file=- --project "$PROJECT_ID" >/dev/null
  echo "  ✔ $1"
}
rand() { LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c "$1"; }

add mysql-root-password "$(rand 32)"
add mysql-app-password "$(rand 32)"
add dd-app-secret "$(rand 48)"

read -rsp "Mot de passe de l'admin du site (/admin) : " ADMIN_PW; echo
HASH=$(php -r 'echo password_hash($argv[1], PASSWORD_BCRYPT, ["cost" => 13]);' "$ADMIN_PW")
add dd-admin-password-hash "$HASH"

echo "Envoi des e-mails : collez le DSN Symfony Mailer."
echo "  Exemple Gmail (mot de passe d'application) : smtp://votre.adresse%40gmail.com:MOTDEPASSEAPPLI@smtp.gmail.com:587"
read -rsp "MAILER_DSN : " DSN; echo
add dd-mailer-dsn "$DSN"
echo "Terminé."

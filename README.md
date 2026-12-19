# digital-daily-infra

Infrastructure du site Digital Daily sur Google Cloud : une VM, un cluster k3s, un déploiement GitOps avec Argo CD.

```
GitHub (digital-daily) ── push ──▶ GitHub Actions ── images ──▶ Artifact Registry
                                        │
                                        └── nouveau tag ──▶ ce dépôt ◀── surveille ── Argo CD
                                                                                         │
VM Google Cloud (e2-medium, europe-west1) ─ k3s ─────────────────────────────────────────┘
  ├─ kube-system    Traefik (entrée HTTP/HTTPS), registry-token (accès aux images)
  ├─ cert-manager   certificats Let's Encrypt
  ├─ external-secrets  lit Secret Manager avec le compte de service de la VM
  ├─ data           MySQL 8.4 + sauvegarde quotidienne vers GCS
  └─ digital-daily  site Symfony (Nginx + PHP-FPM), migrations à chaque déploiement
```

## Contenu

| Dossier | Rôle |
| --- | --- |
| `terraform/` | VM, IP fixe, pare-feu, Artifact Registry, bucket de sauvegardes, secrets (vides), accès GitHub Actions sans clé |
| `k8s/bootstrap/` | Application racine d'Argo CD et sa configuration |
| `k8s/apps/` | Une Application Argo CD par brique, déployées dans l'ordre (sync-waves) |
| `k8s/platform/` | Traefik, émetteur Let's Encrypt, accès à Secret Manager, accès aux images |
| `k8s/data/` | MySQL et sauvegardes |
| `k8s/digital-daily/` | Le site |
| `scripts/` | Configuration, secrets, accès au cluster, installation d'Argo CD |

## Principes

- **Tout est dans Git.** On ne modifie jamais le cluster à la main : on modifie ce dépôt, Argo CD applique.
- **Aucun secret dans Git.** Les mots de passe sont dans Secret Manager ; seuls leurs noms apparaissent ici.
- **Aucune clé de compte de service.** La VM utilise son compte de service, GitHub Actions passe par Workload Identity Federation.
- **Rien d'exposé inutilement.** Seuls les ports 80 et 443 sont ouverts. SSH et l'API Kubernetes passent par un tunnel IAP.

---

## Déploiement, étape par étape

Prérequis : `gcloud`, `terraform`, `kubectl`, `php` et `git` installés dans WSL ; projet GCP créé, relié à la facturation, API activées (étape 1 du guide précédent).

```bash
export PROJECT_ID=digital-daily-ht        # votre ID de projet
export EMAIL=toiwilouhassane@gmail.com    # certificats, contact et compte admin
gcloud config set project $PROJECT_ID
```

### 1. Bucket pour l'état Terraform

```bash
gcloud storage buckets create gs://$PROJECT_ID-tfstate --location=europe-west1 --uniform-bucket-level-access
gcloud storage buckets update gs://$PROJECT_ID-tfstate --versioning
```

### 2. Renseigner les valeurs du projet

```bash
./scripts/configure.sh $PROJECT_ID $EMAIL
```

### 3. Créer l'infrastructure

```bash
cd terraform
terraform init -backend-config="bucket=$PROJECT_ID-tfstate"
terraform validate
terraform plan        # relisez : ce qui va être créé
terraform apply
terraform output      # notez l'IP et les valeurs pour GitHub
cd ..
```

La VM installe k3s toute seule au premier démarrage (2 à 3 minutes).

### 4. Remplir les secrets

```bash
./scripts/create-secrets.sh
```

Le script génère les mots de passe MySQL et la clé Symfony, puis vous demande :
- le **mot de passe de l'admin** du site ;
- le **DSN d'envoi d'e-mails**. Avec Gmail : activez la validation en deux étapes, créez un « mot de passe d'application », puis `smtp://toiwilouhassane%40gmail.com:MOTDEPASSEAPPLI@smtp.gmail.com:587`.

### 5. Pousser ce dépôt sur GitHub

```bash
git init -b main && git add . && git commit -m "Infrastructure Digital Daily"
git remote add origin https://github.com/toiwilou/digital-daily-infra.git
git push -u origin main
```

Ce dépôt ne contient aucun secret : il peut être **public**, ce qui en fait aussi une vitrine pour votre portfolio. S'il reste privé, créez un jeton GitHub fine-grained en lecture seule (Contents: Read-only) pour Argo CD, utilisé à l'étape 8.

### 6. Pousser le site et lancer la première livraison

Dans le dépôt `digital-daily`, sous Settings > Secrets and variables > Actions :

| Type | Nom | Valeur |
| --- | --- | --- |
| Variable | `GCP_PROJECT_ID` | votre ID de projet |
| Variable | `GCP_REGION` | `europe-west1` |
| Variable | `WIF_PROVIDER` | sortie `github_wif_provider` |
| Variable | `CI_SERVICE_ACCOUNT` | sortie `github_ci_service_account` |
| Secret | `INFRA_REPO_TOKEN` | jeton fine-grained, « Contents: Read and write » sur `digital-daily-infra` |

Puis poussez le site sur `main`. La CI teste, construit et envoie les images, puis remplace le tag `initial` de `k8s/digital-daily/kustomization.yaml` par le commit déployé. Vérifiez que ce commit apparaît bien dans `digital-daily-infra`.

### 7. Accéder au cluster

```bash
./scripts/kubeconfig.sh            # terminal 1 : laisse le tunnel ouvert
export KUBECONFIG=~/.kube/digital-daily.yaml   # terminal 2
kubectl get nodes                  # le nœud doit être « Ready »
```

### 8. Installer Argo CD

```bash
./scripts/install-argocd.sh
# dépôt privé : GITHUB_READ_TOKEN=ghp_xxx ./scripts/install-argocd.sh

# Premier jeton d'accès aux images, sans attendre les 10 minutes du CronJob :
kubectl -n kube-system create job --from=cronjob/registry-token registry-token-init
```

Suivi du déploiement :

```bash
kubectl -n argocd get applications          # toutes doivent passer « Synced / Healthy »
kubectl -n digital-daily get pods
kubectl -n argocd port-forward svc/argocd-server 8443:443   # interface : https://localhost:8443
```

### 9. Tester avant de basculer le domaine

```bash
IP=$(cd terraform && terraform output -raw ip_publique)
curl -k --resolve digital-daily.fr:443:$IP https://digital-daily.fr/readyz     # {"status":"ok"}
```

Le certificat n'est pas encore valide (`-k`) : Let's Encrypt ne peut le délivrer qu'une fois le domaine pointé vers la VM.

### 10. Basculer le domaine (chez Hostinger)

Dans hPanel > Domaines > `digital-daily.fr` > DNS :

| Type | Nom | Valeur |
| --- | --- | --- |
| A | `@` | l'IP de la VM |
| A | `www` | l'IP de la VM |
| A | `website` | l'IP de la VM |

Supprimez les anciens enregistrements A et CNAME qui pointent vers Hostinger pour ces noms. Ne touchez pas aux enregistrements MX, si vous en avez.

Le certificat est délivré quelques minutes après la propagation :

```bash
kubectl -n digital-daily get certificate     # READY = True
```

Le site est alors en ligne sur https://digital-daily.fr. `www` et `website` y redirigent.

**Avant l'expiration de l'hébergement Hostinger**, exportez si besoin les messages reçus par l'ancien formulaire : ils sont dans la base de l'ancienne API.

---

## Au quotidien

| Action | Comment |
| --- | --- |
| Déployer le site | `git push` sur `main` dans `digital-daily` |
| Revenir à la version précédente | `git revert` du dernier commit de tag dans ce dépôt |
| Voir les logs | `kubectl -n digital-daily logs deploy/site -c app` (ou `-c web`) |
| Voir les sauvegardes | `gcloud storage ls gs://$PROJECT_ID-backups/mysql/` |
| Lancer une sauvegarde | `kubectl -n data create job --from=cronjob/mysql-backup backup-manuel` |
| Changer un secret | `gcloud secrets versions add NOM --data-file=-`, puis attendre une heure ou redémarrer le pod |
| Agrandir la VM | `machine_type = "e2-standard-2"` dans `terraform.tfvars`, puis `terraform apply` (courte coupure) |

### Restaurer une sauvegarde

```bash
gcloud storage cp gs://$PROJECT_ID-backups/mysql/AAAA-MM-JJ_HHMM.sql.gz .
gunzip -c AAAA-MM-JJ_HHMM.sql.gz | kubectl -n data exec -i mysql-0 -- \
  sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD"'
```

### Coûts

- VM e2-medium, disque de 30 Go, IP fixe : l'essentiel de la facture.
- Artifact Registry : seules les 10 dernières images sont gardées.
- Sauvegardes : supprimées après 30 jours.
- L'alerte de budget prévient, elle ne bloque pas. Pour tout supprimer : `terraform destroy`.

## Prochaines étapes

- [ ] TranZit : namespace `tranzit`, API Symfony et back-office Angular.
- [ ] Monitoring : Prometheus et Grafana (prévoir le passage en 8 Go).
- [ ] Plusieurs nœuds, ou GKE.

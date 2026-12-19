locals {
  name = "digital-daily"
  apis = [
    "compute.googleapis.com",
    "artifactregistry.googleapis.com",
    "secretmanager.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
    "sts.googleapis.com",
    "iap.googleapis.com",
    "storage.googleapis.com",
  ]
  # Secrets dont la valeur est ajoutée à la main (voir README) : jamais dans Git ni dans Terraform.
  secrets = [
    "mysql-root-password",
    "mysql-app-password",
    "dd-app-secret",
    "dd-admin-password-hash",
    "dd-mailer-dsn",
  ]
}

resource "google_project_service" "apis" {
  for_each           = toset(local.apis)
  service            = each.value
  disable_on_destroy = false
}

# ---------------------------------------------------------------- Réseau

resource "google_compute_address" "k3s" {
  name       = "${local.name}-ip"
  region     = var.region
  depends_on = [google_project_service.apis]
}

resource "google_compute_firewall" "web" {
  name          = "${local.name}-allow-web"
  network       = "default"
  direction     = "INGRESS"
  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["k3s"]

  allow {
    protocol = "tcp"
    ports    = ["80", "443"]
  }
}

# SSH uniquement via Identity-Aware Proxy (gcloud compute ssh --tunnel-through-iap) :
# le port 22 n'est pas ouvert sur Internet, ni l'API Kubernetes (6443).
resource "google_compute_firewall" "iap_ssh" {
  name          = "${local.name}-allow-iap-ssh"
  network       = "default"
  direction     = "INGRESS"
  source_ranges = ["35.235.240.0/20"]
  target_tags   = ["k3s"]

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}

# ---------------------------------------------------------------- VM k3s

resource "google_service_account" "node" {
  account_id   = "${local.name}-node"
  display_name = "VM k3s Digital Daily"
}

resource "google_project_iam_member" "node" {
  for_each = toset([
    "roles/artifactregistry.reader",
    "roles/secretmanager.secretAccessor",
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
  ])
  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.node.email}"
}

resource "google_compute_instance" "k3s" {
  name         = "${local.name}-k3s"
  machine_type = var.machine_type
  zone         = var.zone
  tags         = ["k3s"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = var.disk_size_gb
      type  = "pd-balanced"
    }
  }

  network_interface {
    network = "default"
    access_config {
      nat_ip = google_compute_address.k3s.address
    }
  }

  service_account {
    email  = google_service_account.node.email
    scopes = ["cloud-platform"]
  }

  shielded_instance_config {
    enable_secure_boot          = true
    enable_vtpm                 = true
    enable_integrity_monitoring = true
  }

  metadata = {
    enable-oslogin = "TRUE"
    startup-script = templatefile("${path.module}/startup.sh.tftpl", {
      public_ip = google_compute_address.k3s.address
    })
  }

  # Le script ne s'exécute vraiment qu'au premier démarrage (k3s déjà installé ensuite).
  lifecycle {
    ignore_changes = [metadata["startup-script"]]
  }

  depends_on = [google_project_service.apis, google_project_iam_member.node]
}

# ---------------------------------------------------------------- Images Docker

resource "google_artifact_registry_repository" "images" {
  repository_id = local.name
  location      = var.region
  format        = "DOCKER"
  description   = "Images du site Digital Daily et de TranZit"

  cleanup_policies {
    id     = "garder-les-10-dernieres"
    action = "KEEP"
    most_recent_versions {
      keep_count = 10
    }
  }

  cleanup_policies {
    id     = "supprimer-les-anciennes"
    action = "DELETE"
    condition {
      older_than = "2592000s" # 30 jours
    }
  }

  depends_on = [google_project_service.apis]
}

# ---------------------------------------------------------------- Sauvegardes MySQL

resource "google_storage_bucket" "backups" {
  name                        = "${var.project_id}-backups"
  location                    = var.region
  uniform_bucket_level_access = true
  public_access_prevention    = "enforced"

  lifecycle_rule {
    condition { age = var.backup_retention_days }
    action { type = "Delete" }
  }
}

resource "google_storage_bucket_iam_member" "node_backups" {
  bucket = google_storage_bucket.backups.name
  role   = "roles/storage.objectCreator"
  member = "serviceAccount:${google_service_account.node.email}"
}

# ---------------------------------------------------------------- Secrets (contenants vides)

resource "google_secret_manager_secret" "app" {
  for_each  = toset(local.secrets)
  secret_id = each.value

  replication {
    auto {}
  }

  depends_on = [google_project_service.apis]
}

# ---------------------------------------------------------------- GitHub Actions (sans clé)

resource "google_iam_workload_identity_pool" "github" {
  workload_identity_pool_id = "github"
  display_name              = "GitHub Actions"
  depends_on                = [google_project_service.apis]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-oidc"
  display_name                       = "GitHub OIDC"

  attribute_mapping = {
    "google.subject"             = "assertion.sub"
    "attribute.repository"       = "assertion.repository"
    "attribute.repository_owner" = "assertion.repository_owner"
  }
  # Seuls les dépôts de ce compte GitHub peuvent s'authentifier.
  attribute_condition = "assertion.repository_owner == '${var.github_owner}'"

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

resource "google_service_account" "ci" {
  account_id   = "${local.name}-ci"
  display_name = "GitHub Actions : envoi des images"
}

resource "google_artifact_registry_repository_iam_member" "ci_writer" {
  location   = google_artifact_registry_repository.images.location
  repository = google_artifact_registry_repository.images.name
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:${google_service_account.ci.email}"
}

resource "google_service_account_iam_member" "ci_wif" {
  for_each           = toset(var.github_app_repositories)
  service_account_id = google_service_account.ci.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.repository/${var.github_owner}/${each.value}"
}

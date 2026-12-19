output "ip_publique" {
  description = "Adresse IP à mettre dans les DNS (enregistrements A)"
  value       = google_compute_address.k3s.address
}

output "vm" {
  value = google_compute_instance.k3s.name
}

output "registry" {
  description = "Préfixe des images Docker"
  value       = "${var.region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.images.repository_id}"
}

output "backups_bucket" {
  value = google_storage_bucket.backups.name
}

output "github_wif_provider" {
  description = "Variable GitHub WIF_PROVIDER"
  value       = google_iam_workload_identity_pool_provider.github.name
}

output "github_ci_service_account" {
  description = "Variable GitHub CI_SERVICE_ACCOUNT"
  value       = google_service_account.ci.email
}

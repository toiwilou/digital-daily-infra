variable "project_id" {
  description = "ID du projet Google Cloud"
  type        = string
}

variable "region" {
  description = "Région Google Cloud"
  type        = string
  default     = "europe-west1"
}

variable "zone" {
  description = "Zone de la VM"
  type        = string
  default     = "europe-west1-b"
}

variable "machine_type" {
  description = "Type de VM. e2-medium = 2 vCPU, 4 Go ; e2-standard-2 = 2 vCPU, 8 Go"
  type        = string
  default     = "e2-medium"
}

variable "disk_size_gb" {
  description = "Taille du disque de la VM (Go)"
  type        = number
  default     = 30
}

variable "github_owner" {
  description = "Compte GitHub qui possède les dépôts"
  type        = string
  default     = "toiwilou"
}

variable "github_app_repositories" {
  description = "Dépôts autorisés à pousser des images sur Artifact Registry"
  type        = list(string)
  default     = ["digital-daily"]
}

variable "backup_retention_days" {
  description = "Durée de conservation des sauvegardes MySQL (jours)"
  type        = number
  default     = 30
}

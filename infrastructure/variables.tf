variable "oidc_issuer_url" {
  description = "OIDC issuer URL the kind cluster mints SA tokens with. Already registered as an IAM OIDC provider by the bootstrap."
  type        = string
  default     = "http://oidc.irsa.local/"
}

variable "oidc_provider_arn" {
  description = "ARN of the OIDC provider registered in LocalStack (pre-created by bootstrap)."
  type        = string
  default     = "arn:aws:iam::000000000000:oidc-provider/oidc.irsa.local"
}

variable "namespace" {
  description = "Kubernetes namespace where the app ServiceAccounts will live."
  type        = string
  default     = "default"
}

variable "apps" {
  description = "App names — each one expects its own ServiceAccount (<name>-sa) and IAM role."
  type        = list(string)
  default     = ["node", "go", "python"]
}

variable "queue_name" {
  type = string
  default = "app-queue"
}
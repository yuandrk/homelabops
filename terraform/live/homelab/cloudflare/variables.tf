variable "cloudflare_api_token" {
  type        = string
  sensitive   = true
  description = "API token with DNS edit permissions"
}
variable "cloudflare_zone_id" {
  type        = string
  description = "Static Zone ID until provider bug is fixed"
}

variable "cloudflare_account_id" {
  type        = string
  description = "Cloudflare Account ID (not Zone ID)"
}

variable "access_okta_client_id" {
  type        = string
  sensitive   = true
  description = "Client ID of the Okta app \"Cloudflare Access\" (okta-gitops)"
}

variable "access_okta_client_secret" {
  type        = string
  sensitive   = true
  description = "Client secret of the Okta app \"Cloudflare Access\""
}

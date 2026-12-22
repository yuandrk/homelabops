# Cloudflare Access: these sites ask for an Okta sign-in before a request reaches the tunnel.
# Okta decides who gets in: its app "Cloudflare Access" (okta-gitops) is assigned to one group
# and requires a second factor, so no email address has to appear here.
#
# Not here on purpose: photos (its phone app and shared links cannot sign in) and fleet (its
# agents report to the same hostname).
#
# If Okta is down, remove the site's application in the Zero Trust dashboard; the app's own
# login is still behind it.
locals {
  access_services = toset(["kite", "grafana"])
}

resource "cloudflare_zero_trust_access_identity_provider" "okta" {
  account_id = var.cloudflare_account_id
  name       = "Okta"
  type       = "oidc"

  config = {
    client_id     = var.access_okta_client_id
    client_secret = var.access_okta_client_secret
    auth_url      = "https://okta.yuandrk.net/oauth2/v1/authorize"
    token_url     = "https://okta.yuandrk.net/oauth2/v1/token"
    certs_url     = "https://okta.yuandrk.net/oauth2/v1/keys"
    scopes        = ["openid", "email", "profile"]
    pkce_enabled  = true
  }
}

resource "cloudflare_zero_trust_access_policy" "okta" {
  account_id = var.cloudflare_account_id
  name       = "Signed in with Okta"
  decision   = "allow"

  include = [{
    login_method = {
      id = cloudflare_zero_trust_access_identity_provider.okta.id
    }
  }]
}

resource "cloudflare_zero_trust_access_application" "services" {
  for_each = local.access_services

  account_id = var.cloudflare_account_id
  name       = each.key
  type       = "self_hosted"
  domain     = local.tunnel_services_map[each.key].hostname

  allowed_idps              = [cloudflare_zero_trust_access_identity_provider.okta.id]
  auto_redirect_to_identity = true
  session_duration          = "24h"

  policies = [{
    id         = cloudflare_zero_trust_access_policy.okta.id
    precedence = 1
  }]
}

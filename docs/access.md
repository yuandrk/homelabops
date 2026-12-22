# Access

Who can log in where, and the way in when Okta is down.

## Identity provider

Okta, issuer `https://okta.yuandrk.net`: the org authorization server behind a custom domain
(`c21d197`), not `/oauth2/default`. Every OIDC client in the homelab uses this issuer. Okta's own
state (apps, groups, assignments, policies) is Terraform in
[okta-gitops](https://github.com/yuandrk/okta-gitops); this page covers only the homelab side.

- **Groups.** `IT` (described as "Homelab admins (Kite)") and `Andriuk corp` ("Main users").
  Both hold only Yurii's own accounts.
- **MFA.** The org's global sign-on policy does not require a second factor. Kite's app policy
  has a `Require MFA` rule.

## Login surfaces

| Surface | How you log in | Who gets in | Break-glass |
|---------|----------------|-------------|-------------|
| Kite, `kite.yuandrk.net` | Okta OIDC, Web app, `client_secret_post`, callback `/api/auth/callback` | Okta: assignment to group `IT`. Kite gives the admin role from the `groups` claim and by email. Its OAuth, RBAC and super-user settings come from the `kite-config` ConfigMap, so the UI shows them read-only: change them in git | Local `admin`, password in `kite-credentials` |
| Grafana, `grafana.yuandrk.net` | Local login | `grafana-admin-credentials` | The same login |
| Fleet, `fleet.yuandrk.net` | Okta SAML, also from the Okta dashboard tile ([okta-gitops runbook](https://github.com/yuandrk/okta-gitops/blob/main/docs/runbook.md#sign-in-to-fleet-with-okta)) | Okta: assignment to group `IT`; Fleet signs in its existing user with that email | A local admin with password login, password in 1Password |
| Immich, ActualBudget | Each app's own login | Whatever is set in the app's UI, which is not in git | |
| SSH to the nodes | Keys only, on the [ports listed here](network-architecture.md#listening-ports) | `yuandrk`, who can then sudo without a password | |
| Admin kubeconfig | `/etc/rancher/k3s/k3s.yaml` on k3s-master (root-only), copied to `~/.kube/config` | `system:masters`, readable by anything running as `yuandrk`. Hermes has [its own user](hermes-sandbox.md#what-this-is-and-is-not) and cannot read it | |

k3s's bundled `kubectl` reads `/etc/rancher/k3s/k3s.yaml` whenever `KUBECONFIG` is unset, even
when `~/.kube/config` exists. As `yuandrk` that file is unreadable, so anything that does not
load the shell profile (a non-interactive `ssh k3s-master kubectl …`, a systemd unit, a script)
fails with `permission denied` until it sets `KUBECONFIG=~/.kube/config`.

The k3s API server still carries Okta OIDC flags from Headlamp's time, in
`/etc/rancher/k3s/config.yaml`. They grant nothing: nothing sends it Okta tokens any more, and
no RBAC binding names an Okta user. They go at the next k3s restart ([TODO](TODO.md#cleanup)).

## Cloudflare Access in front of Kite and Grafana

From the internet, `kite.yuandrk.net` and `grafana.yuandrk.net` first ask for an Okta sign-in at
Cloudflare, then show the app's own login. The sites, the policy and the reasons for leaving
photos and fleet out are in
[access.tf](../terraform/live/homelab/cloudflare/access.tf); who gets in is decided by the group
assigned to the Okta app `Cloudflare Access` in okta-gitops. It guards the public path only: the
wired LAN reaches Traefik without it, so each app keeps its own login.

## Behind the tunnel, HTTPS has to be asserted

TLS ends at Cloudflare and the tunnel speaks plain HTTP to Traefik. An app therefore believes it
is served over `http://` and builds an `http://` redirect URI, which Okta rejects. Each OIDC app
here pins the scheme its own way, and a new one behind the tunnel needs the same:

| App | Fix |
|-----|-----|
| Kite | `HOST=https://kite.yuandrk.net` pins the callback origin |

## Break-glass

When Okta is down:

- **Kite**: the local `admin` login.
- **Fleet**: the local admin with password login.
- **Kite and Grafana from the internet** also stop at Cloudflare Access. Remove the site's
  application in the Zero Trust dashboard, or use `kubectl port-forward`.
- Nothing else depends on Okta.

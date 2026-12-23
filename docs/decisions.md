# Decisions

Why things are the way they are: each entry is the decision, the reason and what it costs, with
the commits as evidence. The component docs hold the details. Newest first. Add an entry when a
change would make a future reader ask "why on earth…?".

## Standing decisions

- **Trunk-based on `main`, no staging.** A merge is a deploy: Flux deploys `main` and CI applies
  Terraform from it. Review is the only gate, and `main` has no branch protection to enforce it.
- **Terraform runs from CI only, and AWS trusts GitHub through OIDC**, so CI holds no AWS keys.
  The `homelab` environment has no required reviewers, so it is not a gate either. The one-time
  stacks were applied from a laptop ([terraform-guide.md](terraform-guide.md)).
- **Hermes runs outside k3s**, as a system unit on k3s-master, because the agent's control channel
  must work when the cluster does not. Its dashboard is no longer published
  ([removed apps](#removed-apps)).

## Log

### 2026-12-23 · Pods in `apps` refuse connections by default

Any pod could reach every database, and Kite, whose account is cluster-admin. Now each pod accepts
only the clients listed in [network-policies.yaml](../apps/network-policies.yaml): the databases
their own app, Kite and Fleet only Traefik. Immich's server stays open to all, because its NodePort
brings in clients with their own addresses.

- **Incoming only.** Limits on outgoing traffic would need the addresses that Immich, Fleet and
  Kite call outside, for little gain here.
- **Cost:** kube-router needs a moment to learn a new pod's address and refuses it until then. In a
  throwaway k3s the nightly Fleet dump failed its first try and sometimes all three, so it now waits
  for the database first. Fleet retries on its own.

### 2026-12-23 · Traefik and cloudflared are node-critical

Since k3s-worker3 retired, everything shares k3s-master's memory. When a node runs out, the kernel
starts with pods that request little, and Traefik and cloudflared stood near the front although
every site depends on them. A request of their real size barely moves them, while
`system-node-critical` exempts them, as it does for metrics-server. Memory limits keep a leak in
either one from taking the node down. Grafana and Immich's Valkey got requests and limits only.

### 2026-12-22 · k3s-worker3 retired

The owner no longer wanted to keep the laptop running. Everything it ran fits on k3s-master.

- **Decision:** Prometheus, Fleet and Immich, with their databases, run on k3s-master. Immich's
  database moved from a native PostgreSQL into the cluster, so its address and version are in git.
  The Hermes sandbox was not worth moving; Hermes keeps its read-only view of the cluster.
- **Cost:** no spare machine. Both cloudflared replicas run on one node, and if k3s-master breaks,
  every service waits for new hardware
  ([runbooks/rebuild-k3s-master.md](runbooks/rebuild-k3s-master.md)).
- If k3s-master runs short of CPU or memory, the way out is a new node or hosting.

### 2026-12-22 · Hermes runs as its own user

It ran as `yuandrk`, whose sudo, docker and lxd groups and admin kubeconfig each amount to root
on k3s-master and the cluster, backup keys included. An agent that reads web pages and messages
should not hold that. Dropping `NOPASSWD` alone would have left the other three.

- **A system unit, not a user unit**, so systemd can mount Hermes' home over `/home/yuandrk` and
  no path in its config, venvs or tools had to change.
- **The vault is id-mapped, not shared through ACLs**, which would change file modes and make
  Syncthing copy them to the other devices.
- **Cost:** Hermes can no longer restart services or fix the host; it reads the journal and the
  cluster and reports.

### 2026-11-28 · Live state is copied under /srv/data before each backup

ActualBudget's SQLite files, the k3s datastore and Hermes' home are copied consistently into
`/srv/data/host-state` by an `ExecStartPre=` of both restic runs, instead of adding paths to the
runs. The units' backup paths stay the same, the copies land on the only disk that is backed up,
and the B2 run gets a fresh copy of its own. The live files stay in the backup too, so nothing
that was restorable before stops being restorable.

- **Cost:** the databases are stored twice in each snapshot (they are small, and restic
  deduplicates unchanged chunks). A failed copy fails the whole run, photos included, so that
  healthchecks.io reports it instead of a stale copy going unnoticed.
- [backup.md](backup.md#consistent-copies)

### 2026-10-17 · Alerts by push and by email, without a chat app

No chat app was wanted for alerts. Alertmanager sends every alert to two services outside the
house: ntfy.sh, which pushes it to the ntfy app on the phone, and healthchecks.io, which emails
it. The restic units on k3s-master report to healthchecks.io too. Because that service is outside
the house, the always-firing Watchdog doubles as a dead man's switch: if the cluster, the power or
the internet goes, the silence is what sends the email. No password lives in the cluster: ntfy.sh
needs no account, and both URLs come from 1Password.

- **Cost:** two public services in the alert path. Anyone who learns the ntfy topic can read the
  pushes and send to it, so the topic is random and kept in 1Password. healthchecks.io emails once
  per area while it stays down, so a second alert there arrives only as a push. Its free plan
  allows 20 checks, and the homelab uses 8.
- [monitoring.md](monitoring.md#alerts)

### 2026-10-17 · No log store

Loki and Alloy were removed with the 16 GB of pod logs they held. In the 14 days before, nothing
but Loki's own canary had queried it, and 91% of what it took in was Loki logging those canary
queries. The stack also held about 1.1 GiB of memory, half of it Alloy on the Raspberry Pi.

- **Cost:** a pod's logs last only as long as the pod: after a reschedule, or with a dead node,
  they are gone. A crash loop still shows its previous run through `kubectl logs --previous`.
- [monitoring.md](monitoring.md#what-runs)

### 2026-10-17 · Prometheus keeps only the metrics something reads

The dashboards read 29 of the 2,314 metric names Prometheus stored, and three quarters of its
series were the k3s API server's own metrics, collected twice because k3s serves them from the
kubelet endpoint as well. Every source now keeps an allowlist sized for the dashboards, Kite's
charts and the alerts planned next, and the chart's default rules are off: most read what is
gone, and three of their critical alerts never stopped firing on k3s. With that few series, a
year of history fits on the volume, so App Usage can look back a year.

- **Cost:** a metric outside the lists has no history; adding one is a commit, and its history
  starts there. node-exporter is listed too, including the disk I/O and pressure metrics that
  showed the [2026-10-05 hang](#2026-10-10--important-data-on-k3s-master-in-three-copies), and the
  next incident may need something else.
- [monitoring.md](monitoring.md#only-listed-metrics-are-kept)

### 2026-10-11 · No Flux webhook

`flux-webhook.yuandrk.net` had no `Receiver` behind it and GitHub never called it: Flux's
one-minute poll of `main` is what picks up merges. The route was removed rather than completed,
which leaves one public hostname fewer. [gitops.md](gitops.md#flux-kustomizations)

### 2026-10-11 · Custom alert rules removed until they have a purpose

`homelab-monitoring-rules` (18 alerts) lacked the `release: kube-prometheus-stack` label, so
Prometheus never loaded it, and with Alertmanager off it would have reached no one. It was
deleted rather than fixed; new rules come with a way to deliver them
([monitoring.md](monitoring.md#alerts)).

### 2026-10-10 · Important data on k3s-master, in three copies

On 2026-10-05 the USB-SSD of k3s-worker1 (a budget FIKWOT behind an ASMedia UAS bridge, with the
root filesystem on the same disk) stopped completing I/O while the kernel stayed up and the
journal stayed empty. Photos and the budget were down for five days, and the Immich library
existed only on that disk.

- **Decision:** irreplaceable data lives only under `/srv/data` on k3s-master's NVMe,
  k3s-worker1 is tainted `disposable`, and restic on the host copies everything nightly to
  worker1 and to Backblaze B2. Immich computed on k3s-worker3 and read its
  library over NFS until [December 2026](#2026-12-22--k3s-worker3-retired).
- **Cost:** k3s-master is the single point of failure for the control plane and the data
  ([runbooks/rebuild-k3s-master.md](runbooks/rebuild-k3s-master.md)). The old worker1 volumes
  stayed as a rollback path until 2026-10-28.
- `c36a446`, `7520ed4`, `6f3f9c7`, `d1b40a8`, [backup.md](backup.md)

### 2026-09-26 · The cloudflare provider is pinned by a committed lock file

Without a lock file, every CI run resolved `~> 5.0` to the newest provider, and the new
`include_shadow_metadata` attribute of 5.26.0 failed the apply on `main`. The lock file is now
committed and Renovate bumps it in a PR, where the plan shows the effect first. It is the only
stack under Renovate because it is the only one CI applies. `9f8076c`,
[renovate-config.md](renovate-config.md#what-it-covers)

### 2026-09-26 · Kite's auth config lives in git

Kite reads OAuth, RBAC and its super-user from a ConfigMap (`KITE_CONFIG_FILE`) and shows them
read-only, so a login change is a reviewed commit, not a click nobody can trace. `51f5683`

### 2026-08-22 · Hermes dashboard on Okta as a public client, without a fallback

Superseded: Okta retired the app on 2026-10-18 and the public hostname went on 2026-11-28
([removed apps](#removed-apps)). Kept for the reasoning.

- **Public client with PKCE.** Given a client secret, Hermes sends HTTP Basic credentials and
  `client_id` in the body, which Okta rejects with a 401. Okta cannot turn a Web app into a
  Native one, so the app was recreated as Native.
- **`basic_auth` was removed** once SSO worked, because the dashboard is on the internet. If
  Okta is down, the way in is SSH.
- **Cost:** assignment to `Andriuk corp` is the only gate to the agent's control channel.
- `f1ac2b6`, `5fb7c00`, `b5a658e`

### 2026-08-17 · The hostname decides who can reach an app

The zone's proxied catch-all made every name resolve to Cloudflare, so internal apps needed
NodePorts. Now one DNS-only wildcard, `*.home.yuandrk.net`, points at k3s-master's Tailscale
address, which is CGNAT: it resolves anywhere but connects only from the tailnet. A public app is
a Terraform entry, an internal one only an Ingress host, and no DNS server is involved. `5bb5ef5`,
[network-architecture.md](network-architecture.md)

### 2026-08-15 · The Hermes sandbox is a guardrail, not a boundary

- The namespace **enforces** PodSecurity `baseline`, because `restricted` breaks `pip install`
  and every root-by-default image. `restricted` is the Job template's default instead, and the
  namespace audits it.
- **Every Job waits for its NetworkPolicy.** A short Job was measured running unfiltered before
  kube-router programmed its firewall, so an init container holds the workload until a
  connection the policy must block actually fails.
- **Cost:** no gVisor or Kata, so the kernel is shared, and Hermes could still read the admin
  kubeconfig on the host (until [2026-12-22](#2026-12-22--hermes-runs-as-its-own-user)).
- `6733880`, `f1c27d2`, removed with k3s-worker3 in [December 2026](#2026-12-22--k3s-worker3-retired)

### 2026-08-14 · Fleet's MySQL and Valkey as plain manifests

The chart's MySQL subchart has no node selector and generates its password through a
live-cluster lookup, so it could strand its volume on the Pi. MySQL and Valkey are plain
manifests pinned to one node, with the password in 1Password. CVE scanning is off: multi-GB
feed downloads and a memory burst. `2fdda8e`

### 2026-08-01 · Hosts are changed by hand, and the changes are written down

Ansible was bootstrap-only, untouched for a year, and its `k3s_install` role ran
`k3s-uninstall.sh` on any config change. It was removed, and host state is recorded in
[off-git.md](off-git.md). For the same reason k3s is upgraded by swapping the binary: the
install script drops flags that live only in the unit
([runbooks/upgrade-k3s.md](runbooks/upgrade-k3s.md)). `5cc1b2a`, `10a939b`

### 2026-08-01 · Renovate owns version bumps

Flux's image-reflector and image-automation controllers had nothing to act on, and one had 2,172
restarts. They were removed, and Renovate proposes every image, chart and Flux bump as a PR
([renovate-config.md](renovate-config.md)). `2159950`, `7810b01`

### 2026-08-01 · Apps are removed on usage data

Traefik already counts requests per service, so "is this still used?" is one query and a
dashboard ([monitoring.md](monitoring.md#is-an-app-still-used)). Jellyfin and Whisper were the
first removals it decided. `bbc161f`, `cfe1006`

### 2026-07-05 · No source-IP allowlists

k3s ServiceLB (klipper) masquerades the client address even with `externalTrafficPolicy: Local`,
so Traefik always sees the svclb pod. Replacing the load balancer is out of proportion for a home
media app, so "internal" means not in the tunnel and not in public DNS. The cost: anyone on the
home Wi-Fi can reach an internal app with the right `Host` header. Real per-service access
control would need the Tailscale Kubernetes operator. `42eeedf`

### 2026-05-25 · NVIDIA device plugin removed

Ollama, its only consumer, went the same day. `git revert db40da1` would bring GPU scheduling back,
but the MX130 left with k3s-worker3. `db40da1`, `f9a0fb9`

### 2026-05-24 · cloudflared moved into the cluster

It was a systemd service on the host, with tunnel routes to node ports. Two replicas now run in
`networking` and the routes name in-cluster Services, so pods can move without a Terraform
change. The cost: when the cluster is down, every public hostname is down too. `05daf7e`,
`f817e93`

### 2026-05-24 · No DNS server

Pi-hole was uninstalled from k3s-master; why was not recorded. The nodes resolve through
1.1.1.1 and 1.0.0.1, and internal names were later solved with DNS records instead of a
resolver (see 2026-08-17), so nothing local has to stay up for names to resolve. `5d1882c`

### 2026-05-17 · Secrets in 1Password instead of SOPS

All eight SOPS/age-encrypted Secrets moved to 1Password and reach the cluster through the
operator, so no key material lives in git or on a laptop, and one vault holds the cluster's and
the hosts' credentials. The costs are a hand-made bootstrap token and polling every 6 hours,
forced by the API rate limit (`9eea2a1`). `91b41dc`, [secrets.md](secrets.md)

### 2026-05-10 · Kubernetes login through Okta

Headlamp passes the user's Okta ID token to the k3s API server, which validates it, and RBAC
binds the user. That replaced a shared ServiceAccount token. Behind the tunnel it needed
`X-Forwarded-Proto: https` from a Traefik middleware, and PKCE. The issuer moved to the custom
domain on 2026-06-26 (`c21d197`). `eae210e`…`687fac3`, [access.md](access.md)

Headlamp was removed on 2026-10-11 ([removed apps](#removed-apps)), and with it the only user
of this login.

## Removed apps

| Date | App | Why | Left behind |
|------|-----|-----|-------------|
| 2026-12-22 | Hermes sandbox, with SearXNG and browserless | Not needed; it ran on the retired k3s-worker3 | the vault item `hermes-sandbox-credentials` and Hermes' own settings for it ([TODO](TODO.md#by-hand)) |
| 2026-12-22 | ActualBudget (`budget.yuandrk.net`) | Not used any more | its data in `/srv/data/actualbudget`, still backed up ([TODO](TODO.md)) |
| 2026-11-28 | Hermes dashboard (`hermes.yuandrk.net`) | Not used; its Okta app was deleted in okta-gitops on 2026-10-18, which left a public hostname with no working login. The agent itself stays | `dashboard.oauth` in `~/.hermes/config.yaml` ([TODO](TODO.md#by-hand)); the host unit `hermes-dashboard.service` was disabled and the vault item archived. The routing it needed (selector-less Service, `X-Forwarded-Proto` middleware) is in git history before this removal |
| 2026-11-28 | n8n | Scaled to zero since 2026-10-17 and not missed; its traffic was mostly the n8n MCP connector listing its tools | the final `pg_dump` in `/srv/data/db-dumps/n8n/`, kept on purpose; until cleaned up, the GitHub webhook ([TODO](TODO.md#by-hand)) |
| 2026-10-17 | qBittorrent | Not wanted; 0 web UI requests in 14 days | nothing (its 19 GB of downloads in `/srv/media` were deleted the same day) |
| 2026-10-11 | Headlamp | Not used; Kite covers the Kubernetes UI | the API server's OIDC flags on k3s-master ([TODO](TODO.md#cleanup)); its vault items were archived on 2026-11-28 |
| 2026-08-08 | Glance | Dashboard on NodePort 30081, not wanted after a week | nothing (its vault item was gone by 2026-10-11) |
| 2026-08-08 | Perlite | Read-only Obsidian vault viewer, not wanted after trying it | nothing (the vault was mounted read-only) |
| 2026-08-01 | Jellyfin | 0 ingress requests in 14 days | nothing (its media was deleted with qBittorrent's downloads on 2026-10-17) |
| 2026-08-01 | Whisper | No `POST /v1/audio` in any retained log, only health probes | nothing |
| 2026-08-01 | Stirling-PDF | Unused, and stuck mid-rollout for 14 days | nothing (its vault item was archived on 2026-11-28) |
| 2026-08-01 | MCP Slack Bot | Unused | nothing (its vault item was archived on 2026-11-28) |
| 2026-05-25 | Uptime Kuma, pgAdmin, Ollama | No longer used | nothing (its vault item was archived on 2026-11-28) |
| 2025-11-15 | Authentik | No longer needed (Okta came in 2026-05) | nothing (its vault item was archived on 2026-11-28) |
| 2025-08-30 | Jenkins | Not recorded | nothing |

Commits: `35a8413`, `1c0bdf7`, `cfe1006`, `5edce6a`, `f9a0fb9`, `7ae60cb`, `3668d49`.

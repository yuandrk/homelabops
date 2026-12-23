# GitOps

How a change gets from this repository into the cluster, and the traps specific to this repo.

## Flux Kustomizations

Flux pulls `main` from the GitRepository `flux-system` every minute. That poll is the only
trigger: there is no webhook ([decisions.md](decisions.md#2026-10-11--no-flux-webhook)). The
root Kustomization (`flux-system`, path `clusters/prod`) creates the six below. The arrows are
`dependsOn`:

```mermaid
flowchart LR
    infra["infrastructure<br/>./infrastructure"] --> secrets["secrets<br/>clusters/prod/secrets"]
    infra --> net["infrastructure-networking<br/>cloudflared"]
    monc["monitoring-controllers<br/>Prometheus stack"] --> monconf["monitoring-configs<br/>monitors, dashboards"]
    secrets --> monconf
    apps["apps<br/>./apps"]
```

- `secrets` waits for `infrastructure` because the operator and its CRD come from there.
- `apps` waits for nothing, not even `secrets`. A first deploy can show a short
  `CreateContainerConfigError` until the app's Secret has been synced.
- A hand edit lasts until the Kustomization's next run. To keep one while debugging, use
  `flux suspend kustomization <name> -n flux-system`.

## Adding an app

1. Scaffold it with `/new-app <name> [port] [storageGi]` (Claude Code), which copies the Kite
   pattern into `apps/<name>/base/` and registers it in `apps/kustomization.yaml`.
2. Choose who can reach it by its hostname: `<name>.yuandrk.net` plus an entry in
   `local.tunnel_services` for a public app, `<name>.home.yuandrk.net` alone for a tailnet-only
   one ([network](network-architecture.md#split-horizon-without-a-dns-server)).
3. Put secrets in 1Password and add an `OnePasswordItem` ([secrets.md](secrets.md#adding-a-secret)).
4. Decide where its data lives. If losing it would hurt, pin the app to k3s-master and keep the
   data under `/srv/data`. Only k3s-master is backed up, and a `local-path` volume stays on
   whichever node it was first created on.
5. Add it to the Services table in `README.md`.
6. Open a PR, merge it, then `/reconcile apps`.

## Upgrading

Renovate opens grouped PRs every Monday ([renovate-config.md](renovate-config.md)). For a
targeted upgrade, use `/upgrade-app <app> <version>`. For Helm charts that run several
components, set the image tag per component, not at the top level.

## Removing an app

Check its traffic first ([monitoring](monitoring.md#is-an-app-still-used)). Then, in one commit
where possible:

- [ ] `apps/<app>/`, its line in `apps/kustomization.yaml` and its policies in
      `apps/network-policies.yaml`
- [ ] its `OnePasswordItem` and its line in `clusters/prod/secrets/kustomization.yaml`, in the
      **same** commit ([why](secrets.md#removing-a-secret))
- [ ] its entry in `local.tunnel_services`, if it was public
- [ ] the Services table in `README.md`, and a line in the removal log in
      [decisions.md](decisions.md#removed-apps)

After the merge, Flux prunes the Deployment, Service, Ingress and PVCs. These you clean up by hand:

- [ ] hostPath data on disk (delete it, or keep it on purpose and say so in the removal log)
- [ ] the 1Password item

## Traps in this repo

- **Pods in `apps` refuse connections by default.** A new app, or a new client of a database, needs
  a policy in [network-policies.yaml](../apps/network-policies.yaml). Even an allowed pod is refused
  for its first moments, so a Job there has to retry its first connection
  ([why](decisions.md#2026-12-23--pods-in-apps-refuse-connections-by-default)).
- **An empty or commented-out `kustomization.yaml` breaks the whole Kustomization**, not just
  that app. Remove the directory and its reference instead.
- **Heavy Helm installs can outlive the default 5-minute timeout.** Set `spec.timeout` on the
  HelmRelease. The pods may be healthy while the release reports a failure.
- **Two Kustomizations apply the monitoring stack.** `infrastructure` includes
  `infrastructure/monitoring/base`, which pulls in the kube-prometheus-stack HelmRelease and
  everything under `configs/`. `monitoring-controllers` and `monitoring-configs` apply the same
  objects. The `dependsOn` of `monitoring-configs` therefore does not gate them, and the Flux
  ownership label goes to whichever ran last. Untangle it carefully: dropping the path from one
  side makes that side prune what it believes it owns.

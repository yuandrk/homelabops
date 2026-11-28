# Backlog

All open work and everything nobody has recorded yet, in one place. The other docs describe how
things are; where one of them mentions a gap, it links here. Delete an item in the commit that
closes it.

Last reviewed 2026-11-28 against the repository. The machines were last checked in the
[inventory](runbooks/inventory.md) of 2026-10-11.

## Monitoring

- [ ] Watch the host processes (Tailscale, the NFS server, PostgreSQL, Hermes), which
      node-exporter sees only as machines: a blackbox probe or a systemd exporter. restic already
      reports to healthchecks.io ([backup.md](backup.md#monitoring))

## Reliability

- [ ] Untangle the monitoring stack from the `infrastructure` Kustomization
      ([gitops.md](gitops.md#traps-in-this-repo))
- [ ] Decide whether Terraform applies need an approval: add a required reviewer to the
      `homelab` environment, or accept the merge as the only gate ([terraform-guide.md](terraform-guide.md#ci)).
      The apply step is still named "Apply (after env approval)"
- [ ] Decide what to do with the hand-made proxied catch-all `*.yuandrk.net`. Every name without
      a record of its own now ends in a Cloudflare 522
      ([network-architecture.md](network-architecture.md#split-horizon-without-a-dns-server))

## Backups

- [ ] After the B2 run of 2026-11-29, restore `/srv/data/host-state/actualbudget` from B2 and
      check it the same way as the 2026-11-28 test ([backup.md](backup.md#restore)). Load an
      Immich dump into a throwaway PostgreSQL once, on a machine that has one
- [ ] Nothing under `/srv/data/actualbudget` has changed since the 2026-10-28 migration and the
      newest transaction is from September. Check in the app that it still writes there

## Resources

- [ ] k3s-worker3 memory overcommit: the Immich server limit is 8Gi, consider 6Gi
- [ ] Add limits to the pods that have none: traefik, immich-valkey

## Cleanup

- [ ] k3s-master: delete the inactive `k3s-agent.service`, which carries k3s-worker3's flags, and
      its `k3s-agent.service.env`, which holds a join token (both in `/etc/systemd/system/`)
- [ ] k3s-master keeps `/root/k3s-backup-pre-1.34`, a copy of the server state (join token
      included) from before the 2026-08-01 upgrade, and the workers keep the old binaries as
      `/root/k3s-v1.33.*.bin`. Delete them once a rollback to 1.33 is off the table
- [ ] k3s-worker3: remove `tailscaled` (installed, running, logged out), `sops`, `flux`, `gh`,
      and the kubeconfig in `~/.kube/` whose credentials the API server rejects
- [ ] Every node: drop the per-link DNS server `10.10.0.1` from the wired link in netplan.
      Nothing has answered DNS there since Pi-hole was removed
- [ ] SOPS leftovers: `.sops.yaml`, the `sops -d` permission and age-key read denies in
      `.claude/settings.json`, and `.claude/hooks/guard-secrets.sh`, which should flag committed
      plaintext `kind: Secret` instead
- [ ] Delete the vault items whose consumer is gone: `pgadmin-credentials`,
      `postgres-credentials` (for the PostgreSQL that ran on k3s-worker1),
      `stirling-pdf-credentials`, `mcp-slack-bot-credentials`, `headlamp-oidc-authentik`,
      `headlamp-oidc-okta` and `headlamp-token`, and Headlamp's Okta app if one exists
- [ ] k3s-master: drop the four `oidc-*` entries of `kube-apiserver-arg` in
      `/etc/rancher/k3s/config.yaml` at the next k3s restart, an upgrade for instance. They
      served only Headlamp
- [ ] k3s-master: the Hermes dashboard is no longer published and has no working login. Stop
      and disable `hermes-dashboard.service`, delete its `proxy.conf` drop-in and the
      `dashboard.oauth` block in `~/.hermes/config.yaml`, then the vault item
      `hermes-dashboard-oidc` ([removed apps](decisions.md#removed-apps))
- [ ] GitHub: delete the `CLAUDE_CODE_OAUTH_TOKEN` secret, unused since `9aa8bbb` removed the
      Claude workflows, and the webhook to the removed n8n
- [ ] n8n leftovers: on k3s-worker3, `DROP DATABASE` and `DROP ROLE` for `n8n` in PostgreSQL;
      the vault item `n8n-credentials`

## Unknowns

Nobody has written these down yet. The [inventory](runbooks/inventory.md) collects most of them,
and [off-git.md](off-git.md) marks where each belongs with **Not recorded**.

- What `/etc/k3s-resolv.conf` holds on each node (the pods' upstream DNS)
- The Samba shares on k3s-master and who uses them; the folders and devices Syncthing syncs there
- What `wol-enable.service` and `fix-tailscale-route.service` on k3s-worker3 do
- k3s-worker3's default UFW policy
- Whether the BT router reserves `.223`, `.137` and `.246` by DHCP, and whether a UPS protects
  any node
- The Tailscale ACL: who can reach `10.10.0.0/24`
- Where the `aws-oidc` Terraform state and its `terraform.tfvars` live
- Where the proxied catch-all `*.yuandrk.net` points
- What the 1Password items `k3s-sudo` and `legacy-key-yuandrk (from k3s-worker3)` hold
- Why PostgreSQL on k3s-worker3 is a native install

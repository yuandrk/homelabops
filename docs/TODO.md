# Backlog

All open work and everything nobody has recorded yet, in one place. The other docs describe how
things are; where one of them mentions a gap, it links here. Delete an item in the commit that
closes it.

Last reviewed 2026-11-28 against the repository. The machines were last checked in the
[inventory](runbooks/inventory.md) of 2026-10-11.

## By hand

Steps that need the owner's own accounts, or a person watching the result.

- [ ] GitHub: delete the stale branches `feat/postgres-in-cluster` (never merged, so `main`
      can't bring it back), `claude/vibrant-carson-ti3qqv` and `remove-headlamp` on the
      [branches page](https://github.com/yuandrk/homelabops/branches), or
      `git push origin --delete feat/postgres-in-cluster claude/vibrant-carson-ti3qqv remove-headlamp`
- [ ] GitHub: delete the Actions secret `CLAUDE_CODE_OAUTH_TOKEN`, unused since `9aa8bbb`
      removed the Claude workflows ([Secrets](https://github.com/yuandrk/homelabops/settings/secrets/actions))
- [ ] GitHub: delete the webhook to the removed n8n (`/webhook-test/`)
      ([Webhooks](https://github.com/yuandrk/homelabops/settings/hooks))
- [ ] Claude: remove the n8n MCP connector, which points at the removed app
      ([Connectors](https://claude.ai/settings/connectors))
- [ ] After the B2 run of 2026-11-29 (06:15 UTC), restore `/srv/data/host-state/actualbudget`
      from B2 and check it the same way as the 2026-11-28 test ([backup.md](backup.md#restore)).
      Load an Immich dump into a throwaway PostgreSQL once, on a machine that has one
- [ ] k3s-master: delete the `dashboard.oauth` block of the removed Hermes dashboard from
      `~/.hermes/config.yaml`, run `systemctl --user restart hermes-gateway`, and watch
      `journalctl --user -u hermes-gateway -f` for two minutes. On 2026-11-28 the gateway exited
      about 20 s after such a restart, for no logged reason, so the change was rolled back. A
      prepared copy without the block is `~/.hermes/config.yaml.no-oauth-2026-11-28`. Then
      delete it and the older `config.yaml.bak-2026*` copies, which likely hold the client data
      ([removed apps](decisions.md#removed-apps))
- [ ] Low priority: nothing under `/srv/data/actualbudget` has changed since the 2026-10-28
      migration and the newest transaction is from September. Add a transaction in the app,
      then check on k3s-master that a file there changed: `sudo find /srv/data/actualbudget -mmin -10`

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

## Resources

- [ ] k3s-worker3 memory overcommit: the Immich server limit is 8Gi, consider 6Gi
- [ ] Add limits to the pods that have none: traefik, immich-valkey

## Cleanup

- [ ] k3s-worker3: remove `tailscaled` (installed, running, logged out), `sops`, `flux`, `gh`,
      and the kubeconfig in `~/.kube/` whose credentials the API server rejects
- [ ] Every node: drop the per-link DNS server `10.10.0.1` from the wired link in netplan.
      Nothing has answered DNS there since Pi-hole was removed
- [ ] SOPS leftovers: `.sops.yaml`, the `sops -d` permission and age-key read denies in
      `.claude/settings.json`, and `.claude/hooks/guard-secrets.sh`, which should flag committed
      plaintext `kind: Secret` instead
- [ ] k3s-master: drop the four `oidc-*` entries of `kube-apiserver-arg` in
      `/etc/rancher/k3s/config.yaml` at the next k3s restart, an upgrade for instance. They
      served only Headlamp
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

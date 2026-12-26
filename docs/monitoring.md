# Monitoring

What is collected, where to look, and what does not work yet.

## What runs

| Piece | Details |
|-------|---------|
| Prometheus (kube-prometheus-stack) | On a 10Gi `local-path` volume, amd64 nodes only. Scrapes node-exporter, kube-state-metrics, the kubelets' cAdvisor, `flux-kube-state-metrics`, the Flux controllers and cloudflared (PodMonitors), and Traefik (`additionalScrapeConfigs`, job `traefik`), and keeps only [the listed metrics](#only-listed-metrics-are-kept) |
| Grafana | `grafana.yuandrk.net`, local admin from the `grafana-admin-credentials` Secret. Datasources: Prometheus and Alertmanager |
| Logs | Not stored ([why](decisions.md#2026-10-17--no-log-store)). `kubectl logs` reads what the kubelet keeps on the node for a running container, `--previous` the one before its last restart, and both go with the pod. Host services log to `journalctl` on their node |
| Alertmanager | amd64 nodes only. Hands every alert to ntfy.sh and healthchecks.io, which push and email it ([below](#alerts)) |

Dashboards are ConfigMaps in `infrastructure/monitoring/base/configs/`, loaded by the Grafana
sidecar. Without the tunnel:

```bash
kubectl port-forward -n monitoring svc/kube-prometheus-stack-grafana 3000:80
kubectl port-forward -n monitoring svc/kube-prometheus-stack-prometheus 9090:9090
kubectl get secret -n monitoring grafana-admin-credentials \
  -o jsonpath='{.data.admin-password}' | base64 -d
```

## Only listed metrics are kept

Prometheus keeps the metrics that something reads, and drops the rest as it scrapes
([why](decisions.md#2026-10-17--prometheus-keeps-only-the-metrics-something-reads)). A dashboard
or alert that needs another metric shows no data until the metric is added to its source's list,
and its history starts from that commit.

| Source | Read by | Its list |
|--------|---------|----------|
| node-exporter | the two node dashboards, and the record of a host that hung (disk I/O, pressure) | `prometheus-node-exporter` in the [kube-prometheus-stack HelmRelease](../infrastructure/monitoring/base/controllers/kube-prometheus-stack/release.yaml) |
| kube-state-metrics | Kite, the alerts | `kube-state-metrics`, same file |
| kubelet (cAdvisor) | Kite's pod and node charts, [traffic that skips ingress](#blind-spots) | `kubelet`, same file |
| Traefik | App Usage | the `traefik` job, same file |
| Flux controllers | Flux Cluster Stats | PodMonitor [`flux-system`](../infrastructure/monitoring/base/configs/podmonitor.yaml) |
| `flux-kube-state-metrics` | Flux Cluster Stats, the alerts | none needed: it serves only `gotk_resource_info` |
| cloudflared | the alerts | PodMonitor [`cloudflared`](../infrastructure/monitoring/base/configs/cloudflared-podmonitor.yaml) |

The API server, scheduler, controller-manager, kube-proxy, etcd and CoreDNS are not scraped, and
neither is the monitoring stack itself. The HelmRelease says why for the k3s components.

## Alerts

Alerts arrive as pushes on the phone and as emails, both from services outside the house
([why](decisions.md#2026-10-17--alerts-by-push-and-by-email-without-a-chat-app)). Alertmanager
sends each alert with an `area` label to both:

- **ntfy.sh** pushes every change of an area's alerts to the ntfy app: titled
  `🚨 nodes: NodeNotReady` (or `✅ nodes: resolved`), with one line per alert. Alertmanager writes
  title, text and priority into a short body, and ntfy's inline templates, switched on by the URL,
  read them from it. A firing alert goes out at high priority, which the iPhone shows as
  time-sensitive, through Focus; a resolved one at the default, which Focus silences. The phone
  subscribes to the topic kept in the 1Password item `ntfy`.
- **healthchecks.io** has one check per area. Alertmanager sends it a short body,
  `{"alerts":"<summary> (<alert>). …","status":"firing"}`, which the email quotes; the check reads
  `"status":"firing"` as down and `"status":"resolved"` as up. So an area emails once when it
  breaks and once when it is whole again. While it is down, a second alert in it still pushes but
  sends no new email; the check's event log lists every one.

| Check | Fed by | Emails when |
|-------|--------|-------------|
| `watchdog` | the always-firing `Watchdog` alert, every two minutes | nothing arrived for 15 minutes: Prometheus, Alertmanager, the cluster or the house's internet is down |
| `alerts-nodes` | alerts with `area: nodes` | a node is not Ready, a filesystem is 90% full, memory is 90% used, or a node is above 90 °C |
| `alerts-cluster` | alerts with `area: cluster` | a pod crash-loops or runs out of memory, a workload is short of ready replicas, a Flux object has not been Ready for an hour, or a scrape target is down |
| `alerts-tunnel` | alerts with `area: tunnel` | cloudflared has had no connection for 10 minutes |
| `restic-*` | the four restic units on k3s-master | a run failed, or did not happen on time ([backup.md](backup.md#monitoring)) |

healthchecks.io also pushes `watchdog` and the restic checks to the same ntfy topic. The `alerts-*`
checks do not, because Alertmanager already pushes those with their text.

One push skips Alertmanager: `smartd` on k3s-master reports trouble with the NVMe disk straight to
the topic, through a [hook](runbooks/smartd-ntfy.sh) that takes the place of the mail program the
host does not have. It has no email and no check on healthchecks.io. k3s-worker1's disk is not
covered.

The rules are in [alert-rules.yaml](../infrastructure/monitoring/base/configs/alert-rules.yaml),
the routes in the kube-prometheus-stack HelmRelease, and the URLs in the 1Password items
`healthchecks` and `ntfy`, which reach Alertmanager as Secrets of the same names.
[runbooks/healthchecks.py](runbooks/healthchecks.py) recreates the checks and the item. The
chart's default rules are off: most of them read metrics that are no longer kept, and three of
their critical alerts never stopped firing on k3s.

A new alert needs an `area` label, or it reaches no one, and it can only use kept metrics. Check
that Prometheus loaded it. The image has no `curl` or `wget`, so go through the API server rather
than `kubectl exec`:

```bash
kubectl get --raw /api/v1/namespaces/monitoring/services/kube-prometheus-stack-prometheus:9090/proxy/api/v1/rules \
  | jq -r '.data.groups[].name'
```

## Labels decide what gets picked up

Most "no data" problems here have been a missing label:

| Object | Must carry | Matched by |
|--------|------------|------------|
| PodMonitor | `app.kubernetes.io/component: monitoring` | `podMonitorSelector` in the HelmRelease |
| ServiceMonitor | `release: kube-prometheus-stack` | the chart's default `serviceMonitorSelector` |
| PrometheusRule | `release: kube-prometheus-stack` | the chart's default `ruleSelector` |
| Alert rule | `area`: `nodes`, `cluster` or `tunnel` | Alertmanager's routes in the HelmRelease |
| Dashboard ConfigMap | `grafana_dashboard: "1"` | Grafana sidecar |
| Datasource ConfigMap | `grafana_datasource: "1"` | Grafana sidecar |

A PodMonitor can only select a port the container **declares**. The cloudflared chart serves
metrics on `:2000` without declaring it, so its HelmRelease patches the port in after rendering.

## Flux metrics

The state of every Flux object (`gotk_resource_info`: ready, suspended, revision) comes from
`flux-kube-state-metrics`, a kube-state-metrics Deployment that reads only the Flux kinds through
custom-resource state ([its config](../infrastructure/monitoring/base/configs/flux-kube-state-metrics.yaml)).
The stack's own kube-state-metrics does not collect it. The controllers themselves are scraped
through the PodMonitor `flux-system` on port `http-prom`, for their reconcile durations. Both feed
the Flux Cluster Stats dashboard.

## Is an app still used?

Answer it with data before removing an app. Traefik counts requests per service and Prometheus
scrapes it; k3s's bundled Traefik serves those metrics by default (port `metrics`), so its
`HelmChartConfig` needs nothing for them. The dashboard **App Usage (Traefik)** (uid `app-usage`, default range 14 days) shows
requests per service, the idle ones, the request rate and the response bytes. From a shell:

```bash
kubectl port-forward -n monitoring svc/kube-prometheus-stack-prometheus 19090:9090
curl -s --get --data-urlencode 'query=sort_desc(sum by (service) (increase(traefik_service_requests_total[14d])))' \
  http://127.0.0.1:19090/api/v1/query | jq -r '.data.result[] | "\(.metric.service)\t\(.value[1]|tonumber|floor)"'
```

Service labels look like `apps-immich-server-2283@kubernetes`: namespace, service, port. The
window is capped by the Prometheus retention, a year (`retention` in its HelmRelease).

## Blind spots

Cross-check these before deleting anything:

- **Traffic that skips ingress.** An app can be busy on another protocol, a torrent client
  seeding say, while its web UI sits at zero requests, so check
  `container_network_transmit_bytes_total`. A ClusterIP-only
  service never appears in Traefik's numbers: read its logs, e.g.
  `kubectl logs -n apps deploy/<app> | grep -v /health`.
- **Host processes.** restic, Tailscale and Hermes are visible only
  as machines through node-exporter. Their own health is unobserved.

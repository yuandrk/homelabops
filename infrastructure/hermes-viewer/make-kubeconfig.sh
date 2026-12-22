#!/usr/bin/env bash
# Write Hermes' ~/.kube/config: hermes-viewer, read-only on the whole cluster, without Secrets.
#
# Run on k3s-master as root. To rotate the credential, delete the hermes-viewer-token Secret,
# let Flux recreate it, then run this again.
#
#   sudo ./make-kubeconfig.sh
set -euo pipefail

NS=hermes-sandbox
SA=hermes-viewer
OUT="${OUT:-/home/hermes/.kube/config}"
SERVER="${SERVER:-https://127.0.0.1:6443}"
export KUBECONFIG="${ADMIN_KUBECONFIG:-/etc/rancher/k3s/k3s.yaml}"

# kube-controller-manager fills in the token, a few seconds after Flux creates the Secret.
token=""
for _ in $(seq 1 15); do
    token=$(kubectl -n "$NS" get secret "$SA-token" -o jsonpath='{.data.token}' 2>/dev/null || true)
    [ -n "$token" ] && break
    sleep 2
done
[ -n "$token" ] || { echo "make-kubeconfig.sh: $SA-token has no token yet" >&2; exit 1; }
token=$(printf '%s' "$token" | base64 -d)
ca=$(kubectl -n "$NS" get secret "$SA-token" -o jsonpath='{.data.ca\.crt}')

mkdir -p "$(dirname "$OUT")"
umask 077
cat >"$OUT" <<EOF
apiVersion: v1
kind: Config
clusters:
  - name: homelab
    cluster:
      server: $SERVER
      certificate-authority-data: $ca
users:
  - name: $SA
    user:
      token: $token
contexts:
  - name: homelab
    context:
      cluster: homelab
      user: $SA
current-context: homelab
EOF
chmod 600 "$OUT"
[ "$(id -u)" != 0 ] || chown -R hermes:hermes "$(dirname "$OUT")"
echo "make-kubeconfig.sh: wrote $OUT" >&2

# Prove the scoping holds rather than assuming it.
export KUBECONFIG="$OUT"
kubectl get nodes >/dev/null && echo "  ok (allowed): get nodes" >&2
if kubectl get secrets -n apps >/dev/null 2>&1; then
    echo "  FAIL: 'get secrets' succeeded and should not have" >&2; exit 1
fi
echo "  ok (denied): get secrets" >&2

#!/bin/sh
# Hermes runs as its own user since 2026-12-22 (hermes-gateway.service). This runs its CLI there,
# with the same view and limits as the service, also for the Mac app that connects over SSH.
[ -t 0 ] && [ -t 1 ] && IO=--pty || IO=--pipe
exec sudo -n systemd-run --quiet --collect --wait $IO --service-type=exec \
  -p User=hermes -p Group=hermes -p SupplementaryGroups=systemd-journal \
  -p BindPaths=/home/hermes:/home/yuandrk -p "InaccessiblePaths=/srv/data /srv/share" \
  -p NoNewPrivileges=yes -p CapabilityBoundingSet= -p ProtectSystem=full \
  -p WorkingDirectory=/home/yuandrk -p Environment=HOME=/home/yuandrk \
  -p Environment=KUBECONFIG=/home/yuandrk/.kube/config -p Environment=HERMES_HOME=/home/yuandrk/.hermes -p "Environment=TERM=${TERM:-dumb}" \
  -p "Environment=PATH=/home/yuandrk/.hermes/hermes-agent/node_modules/.bin:/home/yuandrk/.hermes/node/bin:/home/yuandrk/.local/bin:/usr/local/bin:/usr/bin:/bin" \
  /usr/bin/env /home/yuandrk/.hermes/hermes-agent/.hermes/bin/hermes "$@"

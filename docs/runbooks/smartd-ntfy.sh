#!/bin/sh
# Pushes smartd's disk warnings to the ntfy topic Alertmanager uses, because k3s-master has no
# mail program. Installed as /etc/smartmontools/run.d/20ntfy (no dot in the name, run-parts would
# skip it); smartd-runner calls it. The topic is in /etc/smartmontools/ntfy.env (root, 0600).
# docs/monitoring.md in homelabops.
. /etc/smartmontools/ntfy.env
[ -n "$NTFY_TOPIC" ] || { echo "NTFY_TOPIC is not set"; exit 1; }

title="Disk warning on $(hostname): $SMARTD_FAILTYPE"
priority=4
if [ "$SMARTD_FAILTYPE" = EmailTest ]; then
    title="Test: disk warnings from $(hostname) work"
    priority=3
fi

# The URL goes in on stdin: as an argument, every local user could read the topic in ps.
printf 'url = "https://ntfy.sh/%s"\n' "$NTFY_TOPIC" |
    curl -fsS -m 10 --retry 5 -o /dev/null -K - \
        -H "Title: $title" -H "Priority: $priority" -H "Tags: floppy_disk" \
        --data-raw "${SMARTD_MESSAGE:-smartd gave no message}"

# Hermes' access to the cluster

The Hermes agent runs on the k3s-master host ([why outside k3s](decisions.md#standing-decisions)),
as its own user `hermes`, without sudo, docker or the admin kubeconfig
([off-git.md](off-git.md#k3s-master), [why](decisions.md#2026-12-22--hermes-runs-as-its-own-user)).
Its `~/.kube/config` is the ServiceAccount `hermes-viewer`: read-only on the whole cluster,
without Secrets. It can say what is wrong, but change nothing.

The account lives in [infrastructure/hermes-viewer](../infrastructure/hermes-viewer/base/viewer.yaml),
in a namespace still called `hermes-sandbox` after the sandbox that was
[removed](decisions.md#removed-apps) with k3s-worker3. `make-kubeconfig.sh` next to it writes the
kubeconfig, and its header says how to rotate the token.

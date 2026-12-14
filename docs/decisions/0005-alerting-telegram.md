# 0005: Alert delivery through Telegram

## Status

Accepted (2026-10-23)

## Context

kube-prometheus-stack ships about a hundred alert rules, including ones for stuck rollouts, crash loops, failed Jobs and filling disks. Alertmanager had no receiver, so these rules evaluated with nobody to tell. A Grafana rollout stayed stuck on a missing Secret key for 71 days without anyone noticing.

This is a single-person homelab. Alerts need to reach one phone, at no cost, without running anything extra in the cluster.

## Decision

Alertmanager sends alerts to a Telegram bot.

- The bot token is a SOPS-encrypted Secret, mounted into Alertmanager and read through `bot_token_file`. It never appears in Helm values.
- Alerts are grouped by `alertname` and `namespace`, wait 30 seconds to collect related alerts, and repeat every 4 hours while they last. Resolved alerts are sent too.
- `Watchdog`, which always fires, is sent to a healthchecks.io check as a dead man's switch. If the pings stop, healthchecks.io notifies me from outside the cluster. Its ping URL is a SOPS-encrypted Secret too.
- The chart's scrape targets for the controller manager, scheduler, proxy and etcd are disabled. k3s runs these inside its own process, so the targets never answer and their alerts would fire forever.

## Consequences

- Every default rule reaches the phone.
- A failed Job keeps `KubeJobFailed` firing until the Job is deleted. Deleting it after reading the failure is the acknowledgement.
- Telegram is an external dependency: if it is down, alerts are not delivered. healthchecks.io covers the opposite case, where the cluster, the node or the network fails. Tested by silencing Watchdog for 15 minutes.
- Alertmanager keeps its notification log and silences on a PVC. In an emptyDir, a pod recreation forgot silences and sent still-active alerts again.

## Alternatives considered

- Slack. It needs a workspace, and the phone is the only destination.

# Container logs in GitLab Observability

The services of this folder log to stdout. A collector on every node of the AKS cluster reads the container
logs of the `qa` and `staging` namespaces and sends them to
[GitLab Observability](https://docs.gitlab.com/operations/observability/observability/) on gitlab.com, where
they are searched from the group's **Observe** menu. The backend cluster of `dotstatsuite-kube-core-rp` has the
same collector and sends to the same group, so one place holds the logs of both stacks.

GitLab Observability is a beta feature, free on every tier during the beta. Logs are kept 15 days, then
deleted; there is no documented volume limit.

| Item | Value |
| --- | --- |
| GitLab group that holds the logs | `sis-cc/.stat-suite` |
| Collector | OpenTelemetry Collector (contrib), daemonset `gitlab-logs` in the namespace `gitlab-logs` |
| Manifests | `azure/gitlab-logs/` (collector), `azure/gitlab-logs/setup/` (namespace and secret) |
| What is sent | stdout and stderr of every container of the `qa` and `staging` namespaces |
| Attributes on every record | `k8s.cluster.name` (`aks-statsuite-frontend`), `k8s.namespace.name`, `k8s.pod.name`, `k8s.container.name`, `service.name` (the container name), `deployment.environment.name` (the namespace) |

## 1. Enable Observability in the group (once, for both clusters)

Needs the Developer role or higher in the group.

1. Open the group on gitlab.com, select **Observe > Setup**, then **Enable Observability**. The page then
   shows the **OTEL endpoint URL**.
2. Select **Observe > API Keys** and create an ingest token, named after its use (`aks-logs`). It is shown
   once.
3. Require the token. Until this is done the endpoint accepts telemetry from anyone who knows its URL:

   ```sh
   curl --request PUT --header "SIGNOZ-API-KEY: <API_KEY>" --header "Content-Type: application/json" \
     --data '{"enabled": true}' "https://<GROUP_ID>.gitlab-o11y.com/api/v1/ingest_auth/state"
   ```

   `<API_KEY>` is an API key of the same **API Keys** page, `<GROUP_ID>` the numeric ID of the group.

Enabling has one side effect: GitLab adds the CI/CD variable `GITLAB_OBSERVABILITY_EXPORT` to the group, and
every pipeline of the group then exports its traces, metrics and logs to the same place. Remove the variable
to keep only the cluster logs.

## 2. Install the collector (once per cluster create)

The collector lives in the cluster and goes with it, like cert-manager and the GitLab agent, so this step is
repeated after every cluster re-create, with the same endpoint and token.

```sh
cp azure/gitlab-logs/setup/gitlab-o11y.secrets.sample azure/gitlab-logs/setup/gitlab-o11y.secrets
# fill in GITLAB_OTLP_ENDPOINT and GITLAB_OTLP_TOKEN (step 1), then:
kubectl apply -k azure/gitlab-logs/setup/
kubectl apply -k azure/gitlab-logs/
kubectl rollout status daemonset/gitlab-logs --namespace=gitlab-logs
```

`gitlab-o11y.secrets` is git-ignored. Give `GITLAB_OTLP_ENDPOINT` without the `/v1/logs` suffix: the
collector adds it.

## 3. Check

```sh
kubectl get pods --namespace=gitlab-logs --output=wide       # one pod per node, Running
kubectl logs daemonset/gitlab-logs --namespace=gitlab-logs --tail=20
```

A collector that cannot deliver logs says so in its own log (`Exporting failed`, with the HTTP status: `401`
is the token, `404` the endpoint). In GitLab, **Observe > Logs** of the group shows the records within a
minute; filter on `k8s.cluster.name`, `deployment.environment.name` or `service.name`.

## 4. Operations

- **Change what is collected**: edit `receivers.file_log.include` in `azure/gitlab-logs/config.yaml` and apply
  the folder again; the daemonset restarts by itself. Adding `/var/log/pods/app-routing-system_*/*/*.log`
  brings the ingress controller's access log, which is the largest log of the cluster.
- **Rotate the token**: create a new one on the **API Keys** page, put it in `gitlab-o11y.secrets`, apply
  `setup/` again, run `kubectl rollout restart daemonset/gitlab-logs --namespace=gitlab-logs`, then delete
  the old token. Both are valid in between.
- **Upgrade the collector**: change the image tag in `azure/gitlab-logs/daemonset.yaml` and apply.
- **Stop and start of the cluster**: nothing to do. The read position of every log file is kept on the node
  (`/var/lib/gitlab-logs-otelcol`), so a restarted collector resumes where it stopped. A new node starts at
  the end of the log files it finds.
- **Remove**: `kubectl delete namespace gitlab-logs`.

## Known gaps

- The log line is sent as it is written. The Node services write JSON, so
  the level and the fields of a line are not separate attributes; parse them in GitLab Observability (log
  pipelines) or add a parser operator to `config.yaml`.
- Kubernetes events and node logs are not collected, only container logs.
- A node that disappears takes its unsent lines with it (at most a few seconds of logs).

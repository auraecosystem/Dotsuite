# GitLab agent for Kubernetes on the AKS front cluster

The [GitLab agent for Kubernetes](https://docs.gitlab.com/user/clusters/agent/) is how a GitLab pipeline
reaches the AKS cluster that runs the front stack of this folder. It is a pod in the cluster that opens an
outbound tunnel to GitLab's agent server (`kas.gitlab.com`); every CI job of an authorized project then gets
a kubeconfig context routed through that tunnel. Nothing inbound is opened on the cluster, no kubeconfig or
service account key is stored as a CI variable (the GKE deploy jobs needed `KUBE_ACCOUNT_KEY` and a runner
inside the OECD project), and the shared gitlab.com runners can deploy to it.

One agent serves one cluster, with every namespace in it. The front cluster has the agent `aks-frontend`;
the core (backend) cluster of `dotstatsuite-kube-core-rp` has its own, `aks-backend`, set up the same way
and documented in its
[gitlab-agent.md](https://gitlab.com/sis-cc/.stat-suite/dotstatsuite-kube-core-rp/-/blob/master/azure/gitlab-agent.md).
Both are registered in `dotstatsuite-quality-assurance`, the project every other .Stat Suite project already
depends on for CI templates, so that the agents are owned by one project and shared from there.

| Item | Value |
| --- | --- |
| Agent name | `aks-frontend` |
| Configuration project | [dotstatsuite-quality-assurance](https://gitlab.com/sis-cc/.stat-suite/dotstatsuite-quality-assurance) |
| Configuration file | `.gitlab/agents/aks-frontend/config.yaml` on the project's **default branch** (`master`); a copy on any other branch is ignored |
| Shared with | every project of the `sis-cc/.stat-suite` group, subgroups included, from protected branches and for the `qa` and `staging` environments only (`ci_access.groups`) |
| Context name in a CI job | `sis-cc/.stat-suite/dotstatsuite-quality-assurance:aks-frontend` |
| Helm release / namespace in the cluster | `aks-frontend` in `gitlab-agent-aks-frontend` |
| Agent server | `grpcs://kas.gitlab.com` (gitlab.com) |

The agent's configuration file is a few lines, and stricter than the backend's from the start:

```yaml
ci_access:
  groups:
    # Every project of the group, subgroups included
    - id: sis-cc/.stat-suite
      protected_branches_only: true   # only jobs on protected branches and tags (develop, master, releases)
      environments:                   # only jobs that declare one of these environments
        - staging
        - qa
```

A job that does not declare `environment: qa` or `environment: staging`, or that runs on an unprotected
branch, sees no agent context at all (see "Troubleshooting"). This is what the front-end deploy jobs
already do, and it keeps a feature-branch pipeline from touching the cluster.

## 1. Create the agent (once per agent, not per cluster)

**1.1 Configuration file.** Add `.gitlab/agents/<AGENT_NAME>/config.yaml` to `dotstatsuite-quality-assurance`
and merge it to `master` **before** registering: GitLab reads the file from the default branch only, and an
agent registered before the file exists runs with the default configuration, which shares it with nobody but
its own project. The file on its own is inert, it describes sharing for an agent that does not exist yet.
For `aks-frontend` the file is on `master`.

**1.2 Register.** In `dotstatsuite-quality-assurance` open **Operate > Kubernetes clusters**, select
**Connect a cluster (agent)**, pick the exact name of the configuration folder (`aks-frontend`) from the
list so that GitLab picks the file up, and select **Create and register**. GitLab shows the agent token once,
together with the Helm command of step 2 with the matching chart and image versions filled in. Keep the token
where the other deployment secrets of this folder live (`setup/`, never in git): whoever holds it can connect
a cluster to the agent and read the source of the configuration project. A lost token is replaced on the
agent's **Access tokens** tab, where the old one is revoked.

## 2. Install the agent in the cluster (once per cluster create)

The agent lives in the cluster and goes with it, like cert-manager and the Solr operator (README steps 1.3
and 1.4), so this step is repeated after every cluster re-create, with the same token. The registration, its
configuration and the context name do not depend on the cluster and stay as they are. Needs the cluster's
kubeconfig (`az aks get-credentials`, README step 1.2) and the Helm CLI.

```sh
helm repo add gitlab https://charts.gitlab.io
helm repo update
helm upgrade --install aks-frontend gitlab/gitlab-agent \
  --version 2.33.0 \
  --namespace gitlab-agent-aks-frontend --create-namespace \
  --set config.token=<AGENT_TOKEN> \
  --set config.kasAddress=grpcs://kas.gitlab.com
kubectl rollout status deployment/aks-frontend-gitlab-agent-v2 --namespace=gitlab-agent-aks-frontend
```

Take the `--version` (and an `--set image.tag=` if the registration command shows one) from the command GitLab
displayed at registration: the agent version has to stay within one minor version of gitlab.com, so an agent
that is not upgraded for a few months stops connecting. Upgrade with the same command and a newer version.
Chart 2.33.0 (agent v19.5.0) is what the backend cluster runs.

The agent page in GitLab shows **Connected** within a minute. In the cluster:

```sh
kubectl get pods --namespace=gitlab-agent-aks-frontend                    # two replicas Running
kubectl logs deployment/aks-frontend-gitlab-agent-v2 --namespace=gitlab-agent-aks-frontend --tail=20
```

The chart gives the agent's service account `cluster-admin`, so a job that uses the agent can do anything in
the cluster; see "Hardening" below for what to change before this becomes a shared environment.

A Helm release cannot be moved between namespaces; to rename the namespace, `helm uninstall` the release,
install again into the new namespace with the same token, and delete the old namespace. The agent is
disconnected for the minute in between.

## 3. Use the agent from a pipeline

Every job of a project under `sis-cc/.stat-suite` that runs on a protected branch with `environment: qa` or
`environment: staging` receives a kubeconfig, its path in `$KUBECONFIG`, with one context per agent shared
with the project. The job image must bring `kubectl` itself; nothing is injected.

The front-end services (`dotstatsuite-data-explorer`, `dotstatsuite-proxy`, `dotstatsuite-config`, ...) deploy
through `ci-templates/fe.yaml` of `dotstatsuite-quality-assurance`, whose `deploy-qa` and `deploy-staging` jobs
extend `.kube-deploy` of `ci-templates/kube.yaml`: the GKE flow with a service account key. The backend
template already has the agent flavour, `.kube-agent-deploy`, which the front jobs switch to with the
frontend context:

```yaml
deploy-qa:
  stage: deploy
  extends: .kube-agent-deploy       # ci-templates/kube.yaml: kubectl set image through the agent context
  variables:
    KUBE_NAMESPACE: qa
    # <configuration project path>:<agent name>, the context GitLab adds to $KUBECONFIG
    KUBE_CONTEXT: sis-cc/.stat-suite/dotstatsuite-quality-assurance:aks-frontend
  rules:
    - if: $CI_COMMIT_REF_NAME == "develop"
  environment:
    name: qa                        # required: the agent is shared for the qa and staging environments only
```

`.kube-agent-deploy` runs `kubectl config use-context $KUBE_CONTEXT`, then `kubectl set image` and
`kubectl set env` on `deployment/$KUBE_DEPLOYMENT` in `$KUBE_NAMESPACE`, exactly what `.kube-deploy` did
after its `gcloud` login. `KUBE_DEPLOYMENT` and `IMAGE` stay the per-service variables they are today.

To apply this folder from a pipeline rather than one image, `kubectl apply -k azure/<ENV>/` works the same
way and needs no secret: the services kustomization reads nothing from the git-ignored `setup/` files,
which only `azure/<ENV>/setup/` does (README step 3.3).

Keep the agent choice out of the service repositories: define `KUBE_CONTEXT` once as a group CI/CD variable of
`sis-cc/.stat-suite`, scoped per environment (`qa` to this agent, another environment to another agent), so
that moving an environment to another cluster is one variable change and no merge request. The backend
cluster is reached the same way with the context `...dotstatsuite-quality-assurance:aks-backend`; a front
job must not use it, the front namespaces do not exist there.

The content of the config service's blob containers (README step 2) is not deployed through the agent: the
`siscc-config-data` pipeline pushes it to the storage account directly with `azcopy` and a SAS token held as
a CI variable, since it writes blobs, not Kubernetes objects.

## 4. Cluster lifecycle

- **Stop and start** (README section 7): nothing to do, the agent pods come back with the nodes and reconnect.
  A job that runs while the cluster is stopped fails on the first `kubectl` call.
- **Delete and re-create** (README sections 7 and 1): run step 2 again with the same token. Do it after
  cert-manager and the Solr operator and before any environment that a pipeline deploys. The old cluster must
  be gone or its agent release uninstalled first: two clusters connected to one agent are both served, in no
  particular order.
- **Rotate the token**: create a new token on the agent's **Access tokens** tab, re-run step 2 with it, then
  revoke the old one there. Both are valid in between, so the agent never disconnects.
- **Remove the agent**: `helm uninstall aks-frontend --namespace=gitlab-agent-aks-frontend`, then delete the
  agent on the Kubernetes clusters page, which revokes its tokens. Pipelines lose the context at that moment.

## 5. Hardening before the sandbox becomes an environment

Two of the three narrowing settings of the backend's runbook are already on: `protected_branches_only` and
the `environments` list. What remains is that a job still acts as the agent's service account, which the
chart binds to `cluster-admin`. The third setting of the same `config.yaml` changes that:

```yaml
ci_access:
  groups:
    - id: sis-cc/.stat-suite
      protected_branches_only: true
      environments:
        - staging
        - qa
      access_as:
        ci_job: {}                    # jobs are impersonated instead of acting as the agent's service account
```

With `access_as: ci_job` the job's rights come from Kubernetes RBAC, not from the chart. The impersonated user
belongs to the group `gitlab:ci_job` (and to `gitlab:project_env:<project id>:<environment slug>` per
environment), so a `RoleBinding` per namespace of the built-in `edit` ClusterRole to that group lets jobs
change deployments and configmaps in `qa` and `staging` and nothing cluster-wide; it belongs in each
environment folder next to the other manifests. Until then, the `cluster-admin` binding the chart created can
also be limited through the chart's `rbac.*` values.

## Troubleshooting

- **`kubectl config get-contexts` shows no agent context in a job.** The project is not authorized: the
  configuration file is not on `master` of `dotstatsuite-quality-assurance`, the agent was registered under a
  name that does not match the folder, the project is outside `sis-cc/.stat-suite`, the branch is not
  protected, or the job declares no `environment` or one other than `qa` and `staging`. The last two are the
  usual cause here, since this agent's configuration enforces them from the start.
- **Agent page says Not connected.** The cluster is stopped, the release was uninstalled with the cluster, or
  the token was revoked (`kubectl logs` of the agent shows `unauthenticated`). Re-run step 2.
- **Agent connects but jobs get `Unauthorized` or `forbidden`.** Version skew (step 2), or RBAC after
  switching to `access_as: ci_job` without the `RoleBinding` (section 5).

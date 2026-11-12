# Solr Cloud (QA, AKS)

The Azure copy of [`../../../qa/solr/README.md`](../../../qa/solr/README.md): the same SolrCloud, run by the
same operator, with what the AKS cluster changes. The scripts here are copies of the GKE ones so that an
Azure deployment needs nothing from the GKE folder; `bootstrap-solr-security.sh` is identical and
`solr-add-user.sh` only has the nip.io URL built in.

## Architecture

The QA environment runs **SolrCloud 9.10.1** via the [Apache Solr Operator](https://solr.apache.org/operator/)
with an embedded ZooKeeper instance.

```mermaid
graph TD
    internet((Internet))

    subgraph aks [AKS Cluster — namespace: qa]

        subgraph ingress_layer [Ingress Layer]
            ingress[Ingress<br/><i>solr-qa.&lt;INGRESS_IP&gt;.nip.io</i><br/>TLS by cert-manager / static IP<br/>NginxIngressController nginx-qa]
        end

        subgraph service_layer [Service Layer]
            svc[solr-service<br/><i>ClusterIP — port 80</i>]
        end

        subgraph solr_operator [Solr Operator — SolrCloud CRD]
            solr[solr-cloud-0<br/><i>Solr 9.10.1 — :8983</i><br/>Basic Auth enabled]
            solr2[solr-cloud-1<br/><i>replica</i>]:::dashed
            solr_pvc[(PVC 10Gi<br/><i>standard-qa / RWO</i>)]
            solr2_pvc[(PVC 10Gi)]:::dashed
            solr_internal[common svc<br/><i>ClusterIP — port 80</i>]
        end

        subgraph zk [ZooKeeper — embedded]
            zk_pod[zk-0<br/><i>:2181 client</i>]
            zk_data[(ZK data<br/><i>security.json</i><br/>cluster state)]
        end

        subgraph consumers [In-cluster Consumers]
            sfs[SFS<br/><i>via common svc</i>]
        end
    end

    internet -->|HTTPS| ingress
    ingress -->|HTTP| svc
    svc --> solr
    svc -.-> solr2
    solr --- solr_pvc
    solr <-->|config & state| zk_pod
    solr2 -.- solr2_pvc
    solr2 <-.-> zk_pod
    zk_pod --- zk_data
    solr_internal --> solr
    solr_internal -.-> solr2
    sfs -->|port 80| solr_internal

    classDef dashed stroke-dasharray: 5 5,opacity:0.6
```

**Components:**

| Manifest | Kind | Role |
|---|---|---|
| `solr-cloud.yaml` | `SolrCloud` (CRD) | Solr instance + embedded ZooKeeper; storage class `standard-qa` (Azure managed disk) instead of GKE's `standard` |
| `solr-service.yaml` | `Service` (ClusterIP) | Exposes Solr on port 80 to the ingress; GKE used a NodePort because its load balancer required one |
| `../ingress.yaml` | `Ingress` | The `solr-qa` host rule, one of the hosts of the environment's single ingress, TLS by cert-manager |

There is no `BackendConfig`: that was the GKE load balancer's health check, and ingress-nginx needs none.
The Solr Operator automatically creates the internal service `solr-cloud-solrcloud-common` used by in-cluster
consumers (e.g. SFS sets `SOLR_HOST=solr-cloud-solrcloud-common`).

The hostname is `solr-qa.<INGRESS_IP>.nip.io` while the sandbox lasts; the committed files carry the IP of
the current resource group and the `sed` of the Azure README (step 3.2) rewrites it, in the manifests, in
`solr-add-user.sh` and in this file.

## Setup

Documentation: https://solr.apache.org/operator/ — chart reference: https://artifacthub.io/packages/helm/apache-solr/solr-operator

The steps are those of the [Azure README](../../README.md); this section only says which.

### 1. Register the CRDs and deploy the Solr Operator

Azure README, step 1.4: the CRDs (cluster-wide) and the operator (Helm release in the `qa` namespace),
once per cluster create.

### 2. Deploy the SolrCloud

The two manifests of this folder are part of the environment kustomization, applied with everything else
(Azure README, step 3.3). There is nothing to apply by hand:

```bash
kubectl apply -k azure/qa/
```

Wait for the pod to become ready:

```bash
kubectl -n qa get pods -l solr-cloud=solr-cloud -w
```

### 3. Bootstrap security

Once the Solr pod is running, run the bootstrap script to enable Basic Auth (Azure README, step 3.4). It
runs against the current kubeconfig context, so the context must be the AKS cluster's:

```bash
# interactive (prompts for admin password)
./azure/qa/solr/bootstrap-solr-security.sh

# or non-interactive
ADMIN_PASS='your-password' ./azure/qa/solr/bootstrap-solr-security.sh
```

The script is **idempotent** and can safely be re-run at any time — **existing users are preserved**. It merges credentials and role assignments already in ZooKeeper (e.g. analyst accounts added via the API or UI) into the new `security.json` before uploading. Only the admin credential and the permission rules are reset to what the script defines.

It:

1. Generates a double-SHA256 credential from the password (static salt `staticsalt123`)
2. Builds `security.json` with authentication and authorization rules
3. Creates two Kubernetes secrets:
   - `solr-security-bootstrap` -- contains `security.json` (referenced by the SolrCloud CRD)
   - `solr-auth` -- `kubernetes.io/basic-auth` secret with admin username/password
4. Fetches the current `security.json` from ZooKeeper and merges existing users into the new config (requires `jq`)
5. Loads the merged `security.json` into ZooKeeper via `solr zk cp` (retries up to 2 minutes if the pod is restarting)

Solr watches ZooKeeper and reloads the security config live -- no restart needed.

On a fresh cluster the SolrCloud waits for the two secrets, so the pod is not there when the script first
runs: it creates the secrets, then stops at "no Solr pod found". The operator starts the pod and bootstraps
`security.json` from the secret itself (ZooKeeper is empty); run the script again once the pod is Running
so that the file in ZooKeeper is the one the script built. The `solr-auth` secret is also what `sfs` reads
its Solr credentials from, so `sfs` stays pending until this step too.

If the bootstrap script is updated (e.g. new permissions or roles), simply re-run it. It will recreate the secrets and reload the new `security.json` into ZooKeeper, keeping all existing users intact. No pod restart required.

## Operations

### Restart

```bash
kubectl patch solrcloud solr-cloud -n qa --type='merge' -p '{"spec":{"customSolrKubeOptions":{"podOptions":{"annotations":{"solr.apache.org/restartId":"manual-restart"}}}}}'
```

> **Note:** Change `manual-restart` to a different value each time to trigger a new restart.

### Scale

Update the number of replicas in `solr-cloud.yaml`. Don't forget to also update `zookeeperRef` in the same file.

### Update Solr version

Update the Solr version in `solr-cloud.yaml`.

### Logs

```bash
kubectl logs -n qa -l solr-cloud=solr-cloud --tail=100 -f
```

## Accessing the Solr UI

| Access | URL / address |
|---|---|
| External (browser) | `https://solr-qa.172.189.105.238.nip.io/solr/` |
| In-cluster | `solr-cloud-solrcloud-common:80` |

The admin console is at `/solr/#/` and requires authentication (see below).

Two endpoints are public (no auth required) for health-checking purposes:
- `/solr/admin/info/system`
- `/solr/admin/info/health`

## User management

### Roles

| Role | Access |
|---|---|
| `admin` | Everything (collections, config, security, UI) |
| `analyst` | Analysis screens, list cores/collections |
| *(no role)* | Read/query and health probes only |

> **Note:** Solr's admin UI is a single-page application — the dashboard and analysis screen share the same entry point (`/admin/ui`), so analysts can navigate to the dashboard. However, most dashboard data (metrics, properties, etc.) won't load because the underlying API calls are blocked by the catch-all rule. Only the analysis screen and core/collection listing will work properly for analysts.

### Adding / updating an analyst user

Analyst users can be managed from outside the cluster — no `kubectl` access required, only the Solr URL and admin credentials.

The first analyst must be created via the script or the API (see below), because the Solr UI only lists roles that are already assigned to at least one user. After a fresh bootstrap only `admin` exists, so `analyst` won't appear in the UI dropdown. Once the first analyst has been created, subsequent analysts can be added directly from the Solr UI.

Use the helper script, which has the nip.io URL of this environment built in:

```bash
./azure/qa/solr/solr-add-user.sh
```

It prompts for admin credentials and the new user's credentials, then calls the Solr Authentication and Authorization APIs to create the user and assign the `analyst` role.

### Manual user management via API

Create or update a user:

```bash
curl -u admin:PASSWORD \
  -H 'Content-type: application/json' \
  -X POST \
  -d '{"set-user": {"alice": "her-password"}}' \
  https://solr-qa.172.189.105.238.nip.io/solr/admin/authentication
```

Assign a role:

```bash
curl -u admin:PASSWORD \
  -H 'Content-type: application/json' \
  -X POST \
  -d '{"set-user-role": {"alice": ["analyst"]}}' \
  https://solr-qa.172.189.105.238.nip.io/solr/admin/authorization
```

## At the cutover

When `solr-qa.siscc.org` points at this cluster, the nip.io name is replaced by it in the three places the
`sed` of the Azure README touches (`../ingress.yaml`, `solr-add-user.sh`, this file); nothing in Solr
itself holds the hostname. Users and their roles live in ZooKeeper, on the Solr volume: they are not
copied from GKE, the index is rebuilt by `sfs`, and the admin password is whatever the bootstrap was run
with here.

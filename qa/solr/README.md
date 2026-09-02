# Solr Cloud (QA)

## Architecture

The QA environment runs **SolrCloud 9.10.1** via the [Apache Solr Operator](https://solr.apache.org/operator/) with an embedded ZooKeeper instance.

```mermaid
graph TD
    internet((Internet))

    subgraph gke [GKE Cluster — namespace: qa]

        subgraph ingress_layer [Ingress Layer]
            ingress[Ingress<br/><i>solr-qa.siscc.org</i><br/>TLS / static IP]
        end

        subgraph service_layer [Service Layer]
            svc[solr-service<br/><i>NodePort — port 80</i>]
            backend[BackendConfig<br/><i>/solr/.../system</i>]
        end

        subgraph solr_operator [Solr Operator — SolrCloud CRD]
            solr[solr-cloud-0<br/><i>Solr 9.10.1 — :8983</i><br/>Basic Auth enabled]
            solr2[solr-cloud-1<br/><i>replica</i>]:::dashed
            solr_pvc[(PVC 10Gi<br/><i>standard / RWO</i>)]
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
    backend -.->|health probe| svc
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
| `solr-cloud.yaml` | `SolrCloud` (CRD) | Solr instance + embedded ZooKeeper |
| `solr-service.yaml` | `Service` (NodePort) | Exposes Solr on port 80, wired to GKE backend |
| `solr-backend.yaml` | `BackendConfig` (GKE) | HTTP health check on `/solr/admin/info/system` |
| `ingress.yaml` | `Ingress` | TLS termination at `solr-qa.siscc.org` |

The Solr Operator automatically creates the internal service `solr-cloud-solrcloud-common` used by in-cluster consumers (e.g. SFS sets `SOLR_HOST=solr-cloud-solrcloud-common`).

## Setup

Documentation: https://solr.apache.org/operator/ — chart reference: https://artifacthub.io/packages/helm/apache-solr/solr-operator

### 1. Register CRDs

Register the Solr and ZooKeeper CRDs to the cluster:

```bash
kubectl create -f https://solr.apache.org/operator/downloads/crds/v0.9.1/all-with-dependencies.yaml
```

### 2. Deploy the Solr Operator

Deploy the operator inside the `qa` namespace via Helm:

```bash
helm repo add apache-solr https://solr.apache.org/charts
helm repo update
helm install solr-operator apache-solr/solr-operator --namespace qa --version 0.9.1
```

> **Note:** 0.9.1 is the version of the Helm chart, not Solr itself.

### 3. Deploy the SolrCloud

```bash
kubectl apply -f solr-cloud.yaml
kubectl apply -f solr-service.yaml
kubectl apply -f solr-backend.yaml
```

Wait for the pod to become ready:

```bash
kubectl -n qa get pods -l solr-cloud=solr-cloud -w
```

### 4. Bootstrap security

Once the Solr pod is running, run the bootstrap script to enable Basic Auth:

```bash
# interactive (prompts for admin password)
./solr/bootstrap-solr-security.sh

# or non-interactive
ADMIN_PASS='your-password' ./solr/bootstrap-solr-security.sh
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
| External (browser) | `https://solr-qa.siscc.org/solr/` |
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

Use the helper script:

```bash
./solr/solr-add-user.sh
```

It prompts for admin credentials and the new user's credentials, then calls the Solr Authentication and Authorization APIs to create the user and assign the `analyst` role.

### Manual user management via API

Create or update a user:

```bash
curl -u admin:PASSWORD \
  -H 'Content-type: application/json' \
  -X POST \
  -d '{"set-user": {"alice": "her-password"}}' \
  https://solr-qa.siscc.org/solr/admin/authentication
```

Assign a role:

```bash
curl -u admin:PASSWORD \
  -H 'Content-type: application/json' \
  -X POST \
  -d '{"set-user-role": {"alice": ["analyst"]}}' \
  https://solr-qa.siscc.org/solr/admin/authorization
```

## Legacy note

The file `solr-standalone.yaml` is a legacy standalone Solr Deployment (single pod, no ZooKeeper, no authentication). It can still be used for very simple setups or by teams that cannot switch to SolrCloud yet, but it will not be maintained going forward. The SolrCloud operator setup described above is the recommended approach.

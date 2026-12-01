# Content of this repository

This repository contains the Kubernetes deployment strategies of the *.Stat Suite front stack* (proxy, config, data-explorer, data-viewer, data-lifecycle-manager, sdmx-faceted-search, share, url-shortener, Mongo, Solr, Keycloak) for the OECD's *qa* and *staging* environments.
These environments are used for the **development** of the .Stat Suite.

The files can be used as an example to deploy the .Stat Suite front stack with Kubernetes.

> **Please note that the configuration values used in these examples are public; leaving them as they are is a security threat for a production deployment.**

# Folders

| Folder | Status | Content |
| --- | --- | --- |
| [azure](azure/) | **In use** | The *qa* and *staging* environments on Azure Kubernetes Service (AKS). This is the stack that is deployed and maintained. |
| [gke](gke/) | Legacy, kept as an example | The former *qa* and *staging* environments on Google Kubernetes Engine (GKE). They are no longer deployed: changes are still ported to them, but **untested**, so they may be out of date or not work as they are. |

## azure (current stack)

Each environment (`azure/qa`, `azure/staging`) is a kustomization applied with `kubectl apply -k`.
Start with [azure/README.md](azure/README.md): it describes how to create the cluster, set up the storage of the config service, deploy an environment, bootstrap Solr and Keycloak, and stop or delete the cluster.

Further pages:

- [azure/qa/solr/README.md](azure/qa/solr/README.md): the qa SolrCloud, its security and how to add users.
- [azure/gitlab-logs.md](azure/gitlab-logs.md): container logs sent to GitLab Observability.
- [azure/gitlab-agent.md](azure/gitlab-agent.md): the GitLab agent for Kubernetes, through which a GitLab pipeline reaches the cluster.

## gke (legacy example)

The `gke` folder holds the manifests as they were when the environments ran on GKE, with their own [gke/README.md](gke/README.md) (services, architecture schema, load balancer, DNS and https setup, Docker Hub pull secret). Besides `qa` and `staging` it keeps older material of that cluster: the first `default` namespace, the supercore namespace `qa-sc`, an in-cluster GitLab runner (`gitlab`) and a cert-manager issuer.

It is kept for those who deploy the .Stat Suite front stack on GKE and want a worked example. A change made to the `azure` folder (a new service, a new setting, a new image) is also made in `gke/qa` and `gke/staging`, but nothing is deployed from `gke` any more, so that change is not tested: compare with the corresponding file under `azure` before reusing a `gke` manifest.

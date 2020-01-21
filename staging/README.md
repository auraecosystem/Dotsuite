# dive in
```
gcloud config set project oecd-228113
gcloud config set container/cluster oecd
gcloud config set compute/region europe-west1-b
gcloud container clusters get-credentials oecd --region europe-west1-b
kubectl get pods -n staging -o wide
```

# setup
1. kubectl create -f namespace.json
1. create docker regcred secret from `regcred.sh`
1. create secrets from `secrets.sh`

> NO KEYCLOAK IN STAGING because qa frontend use staging backend, keycloak is in-between

# postgres with helm
1. run `helm install --name postgres-staging -f postgres/values.yaml stable/postgresql --namespace=staging`

# keycloak with helm
1. add codecentric repo:
  `helm repo add codecentric https://codecentric.github.io/helm-charts`
1. install keucloak chart (name is important):
  `helm install --name keycloak-staging -f keycloak/values.yaml codecentric/keycloak --namespace=staging`
1. disable ssl:
  `./kcadm.sh update realms/master -s sslRequired=NONE --server http://localhost:8080/auth --realm master --user admin`

# helm help
- `helm delete <name>`
- `helm ls -a`
- `helm delete --purge <name>`

# solr
1. apply solr init `kubectl apply -f solr.init.yaml`
1. enter the container `kubectl exec -it solr-<hash> -n qa -- bash`
1. create the core `solr create sdmx-facet-search`
1. move the solr file `mv opt/solr/server/solr/*  /data`
1. note: /data should contains files and at least solr.xml
1. remove the worker
1. apply solr `kubectl apply -f solr.yaml`

## redis high availability with helm

- `$ kubectl apply -f redis.yml -n staging`
- remove redis workload
- `$ helm install --name redis -n staging stable/redis-ha`

# sfs
- curl -X DELETE http://sfs-qa-oecd.redpelicans.com/admin/dataflows?api-key=secret | jq
- curl -X DELETE http://sfs-qa-oecd.redpelicans.com/admin/config?api-key=secret | jq
- curl -X POST http://sfs-qa-oecd.redpelicans.com/admin/dataflows?api-key=secret -d {} | jq
- curl -X GET http://sfs-qa-oecd.redpelicans.com/admin/report?api-key=secret | jq
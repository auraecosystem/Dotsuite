# help

## install redis high availability with helm

- `$ kubectl apply -f redis.yml -n staging`
- remove redis workload
- `$ helm install --name redis -n staging stable/redis-ha`

## api key for sfs

- `kubectl create secret generic api-key-secret --from-literal=api-key=<secret> -n staging`

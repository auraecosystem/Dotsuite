# help

## install redis high availability with helm

`$ helm install --name redis -n staging stable/redis-ha`

## api key for sfs

`kubectl create secret generic api-key-secret --from-literal=api-key=<secret> -n staging`

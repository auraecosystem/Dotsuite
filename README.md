# Kube-rp

`kube-rp` is a development kubernetes cluster linked with many gitops pipelines.

Main services are:

* [sdmx-faceted-search](https://gitlab.com/sis-cc/.stat-suite/dotstatsuite-sdmx-faceted-search): NodeJS server with integrated services arround solr
* [proxy](https://gitlab.com/sis-cc/.stat-suite/dotstatsuite-proxy): service router to access clustered apps from external world
* [config](https://gitlab.com/sis-cc/.stat-suite/dotstatsuite-config): centralized http configuration bucket
* [share](https://gitlab.com/sis-cc/.stat-suite/dotstatsuite-share)


Main resources:

* solr: containerized solr server
* redis: redis database
* mongoDB: mongoDB document oriented database


Its target is to host developements arround those services and resources.

It's mainly organized in 2 namespaces: `staging` and `qa`

Applications built from  #develop branches are pushed on `staging` whereas those comming from #master are pushed to `qa`

## Architecture

Each namespace follow this schema, except that `qa` may instanciate many replicas of each service to better fit production environnement.


![archi](./docs/archi.png)


# Kube Tips

## Official Tips

https://kubernetes.io/docs/reference/kubectl/cheatsheet/


## Link GKE with gitlab


https://medium.com/john-lewis-software-engineering/deploying-to-google-kubernetes-engine-from-gitlab-ci-feaf51dae0c1


## Create global static IP

$ gcloud compute addresses create oecd-staging-static-ip --global 

Now use it like:

```
# cat sfs-ingress.yaml
apiVersion: extensions/v1beta1
kind: Ingress
metadata:
  name: sfs-ingress
  namespace: staging
  annotations:
    kubernetes.io/ingress.global-static-ip-name: "oecd-staging-static-ip"
spec:
  backend:
    serviceName: sfs
    servicePort: 8984
```

## HTTPS

It's still an alpha world, I was unable to find a satisfactory solution, but works on 3 ways to use managed certificates with GCE ingress

1. create gce certificates and associate them manually
2. create gce certificates manually and declare them in ingress manifest
3. generate managed certificate


##  Create gce certificates and associate them manually

```
$ gcloud beta compute ssl-certificates create "oecd-cert" --domains oecd.redpelicans.com
$ gcloud compute url-maps list
NAME                                      DEFAULT_SERVICE
k8s-um-default-ingress--2bf6031437a30d3f  backendServices/k8s-be-32392--2bf6031437a30d3f
$ gcloud compute target-https-proxies create https-target --url-map=k8s-um-default-ingress--2bf6031437a30d3f --ssl-certificates=oecd-cert
$ gcloud compute addresses list
NAME                    ADDRESS/RANGE  TYPE  PURPOSE  NETWORK  REGION  SUBNET  STATUS
oecd-staging-static-ip  35.244.225.85                                          IN_USE
$ gcloud compute forwarding-rules create https-global-forwarding-rule --global --ip-protocol=TCP --ports=443 --target-https-proxy=https-target --address oecd-staging-static-ip
$ watch gcloud beta compute ssl-certificates list
NAME       TYPE     CREATION_TIMESTAMP             EXPIRE_TIME                    MANAGED_STATUS
oecd-cert  MANAGED  2019-01-17T02:05:26.353-08:00  2019-04-17T02:16:42.000-07:00  ACTIVE
    oecd.redpelicans.com: ACTIVE
# Add following annotation in proxy.yaml
annotations:
    ingress.kubernetes.io/target-proxy: https-target
$ kubectl apply -f proxy.yaml
```

Work with one certificate, should trying to use more ...

## Create gce certificates manually and declare them in ingress manifest

As before create a managed certificate in gcloud, then refer to it via an ingress annotation:

```
apiVersion: extensions/v1beta1
kind: Ingress
metadata:
  name: ingress
  namespace: default
  annotations:
    kubernetes.io/ingress.global-static-ip-name: "oecd-staging-static-ip"
    ingress.gcp.kubernetes.io/pre-shared-cert: "oecd-cert, oecd-cert1"
    ...
```

Failed ...

see: https://cloud.google.com/kubernetes-engine/docs/how-to/ingress-multi-ssl

3. Generate managed certificate

Never tested ...

see: https://cert-manager.readthedocs.io/en/latest/index.html


## Add hub.docker secret

Add secret for each namespace

```
$ kubectl create secret docker-registry regcred --docker-server=https://index.docker.io/v1/ --docker-username=ebasley --docker-password=<password> --docker-email=eric.basley@redpelicans.com --namespace=default
```

Then add secret in deployment manifests:

```
spec:
      imagePullSecrets:
      - name: regcred
      containers:
      - name: proxy
```

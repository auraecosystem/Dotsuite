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

## Create self signed certificate

```
$ mkdir ssl_cer
$ ssl_cert
$ openssl genrsa -out oecd.key 2048
$ openssl req -new -key oecd.key -out oecd.csr
into your certificate request.
What you are about to enter is what is called a Distinguished Name or a DN.
There are quite a few fields but you can leave some blank
For some fields there will be a default value,
If you enter '.', the field will be left blank.
-----
Country Name (2 letter code) [AU]:FR
State or Province Name (full name) [Some-State]:France
Locality Name (eg, city) []:
Organization Name (eg, company) [Internet Widgits Pty Ltd]:oecd.redpelicans.com
Organizational Unit Name (eg, section) []:
Common Name (e.g. server FQDN or YOUR name) []:oecd.redpelicans.com
Email Address []:eric.basley@redpelicans.com
Please enter the following 'extra' attributes
to be sent with your certificate request
A challenge password []:
An optional company name []:
$ openssl req -x509 -nodes -days 365 -newkey rsa:2048 -keyout ./ssl_cert/oecd.key -out ./ssl_cert/oecd.crt -subj "/CN=oecd.redpelicans.com"
```

Create kube secret

```
$ kubectl create secret tls oecd-cert-secret --key ./ssl_cert/oecd.key --cert ./ssl_cert/oecd.crt
```


## Create self signed certificate

```

```

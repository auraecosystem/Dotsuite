# Kube Tips

## Official Tips

https://kubernetes.io/docs/reference/kubectl/cheatsheet/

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
$ openssl x509 -req -days 365 -in oecd.csr -signkey oecd.key -out oecd.crt
$ gcloud compute ssl-certificates create oecd-self-signed-certificate --certificate oecd.crt --private-key oecd.key
Created [https://www.googleapis.com/compute/v1/projects/oecd-228113/global/sslCertificates/oecd-self-signed-certificate].
NAME                          CREATION_TIMESTAMP
oecd-self-signed-certificate  2019-01-16T06:10:50.995-08:00
```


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
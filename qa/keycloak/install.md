# launch 

````
$ helm install --name keycloak -f values.yaml codecentric/keycloak --namespace=qa
```

# Allow http conx

```
$ docker exec -it keycloak-0 bash
$$ cd keycloak/bin/
$$ ./kcadm.sh config credentials --server http://localhost:8080/auth --realm master --user admin 
Logging into http://localhost:8080/auth as user admin of realm master
Enter password: admin
$$ ./kcadm.sh update realms/master -s sslRequired=NONE
```


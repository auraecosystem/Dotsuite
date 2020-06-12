## Install redis high availability with helm

`$ helm install --name redis -n staging stable/redis-ha`

## api key for sfs

`kubectl create secret generic api-key-secret --from-literal=api-key=<secret> -n staging`

## Backup Redis

* create snapshot + schedule based on redis disks in Compute Engine

## Restore Redis

* create a disk from snapshot in Compute Engine
* attach GCP disk to a  pod (see redis-bkp.yaml)
* stop redis-ha
* rename /data/dump.rdb
* copy redis-bkp:/data/dump.rdb to redis-ha:/data
* restart redis-ha

NB: above procedure is for a single redis instance, for redis-ha, we may have to copy dump.rdb to all instances
=> To be tested ....


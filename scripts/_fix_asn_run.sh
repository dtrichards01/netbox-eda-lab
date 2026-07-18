#!/bin/bash
kubectl delete applyallocation refresh-fabric-dc2-asn -n fabric-dc2 --ignore-not-found
kubectl apply -f /mnt/c/Users/darrenri/Documents/applyallocation-refresh-fabric-dc2-asn.yaml
sleep 25
for cr in nb-fabric-dc2-asn-pool nb-fabric-dc2-isl nb-fabric-dc2-mgmt nb-fabric-dc2-systemip nb-fabric-dc2-vlan-pool; do
  echo "== $cr =="
  kubectl get allocation $cr -n fabric-dc2 -o jsonpath='{.status}' 
  echo
done
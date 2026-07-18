#!/bin/bash
NS=fabric-dc2
kubectl api-resources | grep -i alloc
echo "---"
for cr in nb-fabric-dc2-asn-pool nb-fabric-dc2-isl nb-fabric-dc2-mgmt nb-fabric-dc2-systemip nb-fabric-dc2-vlan-pool; do
  echo "=== $cr ==="
  kubectl get allocation $cr -n $NS -o jsonpath='{.status}' 2>/dev/null | head -c 2000
  echo
  kubectl get allocation $cr -n $NS -o yaml 2>/dev/null | tail -30
  echo
done
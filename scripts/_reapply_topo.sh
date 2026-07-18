#!/bin/bash
set -e
NS=fabric-dc2
kubectl delete applytopology import-fabric-dc2 -n $NS --ignore-not-found --wait=true --timeout=120s
echo "waiting for workflow cleanup..."
for i in $(seq 1 30); do
  if ! kubectl get applytopology import-fabric-dc2 -n $NS &>/dev/null; then break; fi
  sleep 2
done
kubectl apply -f /mnt/c/Users/darrenri/Documents/applytopology-fabric-dc2.yaml
kubectl get applytopology -n $NS
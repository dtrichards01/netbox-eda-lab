#!/usr/bin/env bash
set -euo pipefail
NS=fabric-dc2
kubectl delete applytopology import-fabric-dc2 -n "$NS" --ignore-not-found
sleep 5
kubectl apply -f /mnt/c/Users/darrenri/Documents/applytopology-fabric-dc2.yaml
echo "Waiting for workflow..."
for i in $(seq 1 36); do
  STATE=$(kubectl get applytopology import-fabric-dc2 -n "$NS" -o jsonpath='{.metadata.annotations.workflows\.core\.eda\.nokia\.com/state}' 2>/dev/null || echo "")
  TN=$(kubectl get toponodes -n "$NS" --no-headers 2>/dev/null | wc -l)
  TL=$(kubectl get topolinks -n "$NS" --no-headers 2>/dev/null | wc -l)
  NT=$(kubectl get networktopology -n "$NS" --no-headers 2>/dev/null | wc -l)
  echo "  attempt $i state=$STATE toponodes=$TN topolinks=$TL networktopology=$NT"
  if [[ "$STATE" == "Completed" && "$TN" -ge 6 ]]; then
    break
  fi
  sleep 10
done
kubectl get toponodes -n "$NS"
kubectl get topolinks -n "$NS"
kubectl get networktopology -n "$NS" 2>/dev/null || true
kubectl get applytopology import-fabric-dc2 -n "$NS" -o yaml | tail -20

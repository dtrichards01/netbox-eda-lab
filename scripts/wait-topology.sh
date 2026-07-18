#!/usr/bin/env bash
set -euo pipefail
NS=fabric-dc2
for i in $(seq 1 18); do
  STATE=$(kubectl get applytopology import-fabric-dc2 -n "$NS" -o jsonpath='{.metadata.annotations.workflows\.core\.eda\.nokia\.com/state}' 2>/dev/null || echo "")
  TN=$(kubectl get toponodes -n "$NS" --no-headers 2>/dev/null | wc -l)
  TL=$(kubectl get topolinks -n "$NS" --no-headers 2>/dev/null | wc -l)
  echo "attempt $i: state=$STATE toponodes=$TN topolinks=$TL"
  if [[ "$STATE" == "Completed" && "$TN" -ge 6 && "$TL" -ge 8 ]]; then
    break
  fi
  sleep 10
done
kubectl get applytopology -n "$NS"
kubectl get toponodes -n "$NS"
kubectl get topolinks -n "$NS"
kubectl exec -n eda-system deploy/eda-toolbox -- edactl workflow get -A 2>&1 | tail -10

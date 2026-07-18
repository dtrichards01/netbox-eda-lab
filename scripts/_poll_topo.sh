#!/bin/bash
NS=fabric-dc2
for i in $(seq 1 60); do
  state=$(kubectl get applytopology import-fabric-dc2 -n $NS -o jsonpath='{.metadata.annotations.workflows\.core\.eda\.nokia\.com/state}' 2>/dev/null || echo missing)
  nodes=$(kubectl get toponodes -n $NS --no-headers 2>/dev/null | wc -l)
  links=$(kubectl get topolinks -n $NS --no-headers 2>/dev/null | wc -l)
  echo "poll $i state=$state nodes=$nodes links=$links"
  if [ "$state" = "Succeeded" ] || [ "$state" = "Completed" ]; then break; fi
  if [ "$state" = "Failed" ] || [ "$state" = "Error" ]; then break; fi
  if [ "$nodes" -ge 6 ] && [ "$links" -ge 8 ]; then break; fi
  sleep 10
done
kubectl get applytopology import-fabric-dc2 -n $NS -o yaml | tail -20
kubectl get toponodes -n $NS
kubectl get topolinks -n $NS
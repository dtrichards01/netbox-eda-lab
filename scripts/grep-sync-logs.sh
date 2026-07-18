#!/usr/bin/env bash
kubectl logs -n eda-system deploy/eda-netbox --since=10m 2>&1 | grep 'fabric-dc2' | grep -E 'Eda Toponodes|instanceReconciler|site not|sync' | tail -30

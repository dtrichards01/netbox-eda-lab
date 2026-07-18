#!/usr/bin/env bash
kubectl logs -n eda-system deploy/eda-netbox --since=20m 2>&1 | grep 'fabric-dc2' | grep -v topolink | tail -50

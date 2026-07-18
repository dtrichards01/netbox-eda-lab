#!/usr/bin/env bash
kubectl logs -n eda-system deploy/eda-netbox --since=3m 2>&1 | grep -E 'Eda Toponodes|instance not synced|site not yet|matchedAsn|ASN range|asn-pool|matchedAsnRanges' | tail -30

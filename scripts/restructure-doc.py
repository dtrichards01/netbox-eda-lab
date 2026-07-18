#!/usr/bin/env python3
"""Restructure NetBox-EDA technical documentation to professional layout (v2.0)."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
DOC = ROOT / "docs" / "NetBox-EDA-Technical-Documentation.md"
CHANGELOG = ROOT / "docs" / "CHANGELOG.md"

text = DOC.read_text(encoding="utf-8")

# Extract revision history block
rev_match = re.search(
    r"### Revision history\n\n(\| Version.*?\n\n)---",
    text,
    re.DOTALL,
)
revision_table = rev_match.group(1) if rev_match else ""

# Extract sections 1-2 (scope + definitions)
sec1_match = re.search(r"(## 1\. Scope and audience.*?)(?=\n## Table of contents)", text, re.DOTALL)
sec1_2 = sec1_match.group(1).strip() if sec1_match else ""

# Main body: from ## 3. Architecture onward
body_match = re.search(r"(## 3\. Architecture overview.*)", text, re.DOTALL)
body = body_match.group(1) if body_match else text

# Part dividers before major sections
part_map = {
    "## 3. Architecture overview": (
        "---\n\n# Part I — Foundation\n\n",
        "## 3. Architecture overview",
    ),
    "## 4. Mode A": (
        "\n---\n\n# Part II — Operating Models\n\n",
        "## 4. Mode A",
    ),
    "## 6. Allocations": (
        "\n---\n\n# Part III — IPAM and Multi-Fabric Design\n\n",
        "## 6. Allocations",
    ),
    "## 9. Configuration reference": (
        "\n---\n\n# Part IV — Configuration Reference\n\n",
        "## 9. Configuration reference",
    ),
    "## 10. Implementation procedures": (
        "\n---\n\n# Part V — Implementation and Validation\n\n",
        "## 10. Implementation procedures",
    ),
    "## 11. EDA transactions": (
        "\n---\n\n# Part VI — Operations and Constraints\n\n",
        "## 11. EDA transactions",
    ),
    "## 13. Appendices": (
        "\n---\n\n# Part VII — Appendices\n\n",
        "## 13. Appendices",
    ),
}

for key, (prefix, heading) in part_map.items():
    body = body.replace(f"\n{key}", f"{prefix}{heading}", 1)

# Repo-relative path replacements in body
replacements = [
    (r"C:\\Users\\darrenri\\Documents\\", "../scripts/"),
    (r"C:/Users/darrenri/Documents/", "../scripts/"),
    (r"/mnt/c/Users/darrenri/Documents/", "../scripts/"),
    (r"C:\\Users\\darrenri\\AppData\\Local\\Temp\\", "../manifests/"),
    (r"C:\\Users\\darrenri\\AppData\\Local\\Temp", "../manifests"),
    (r"AppData\\Local\\Temp\\", "manifests/"),
    (r"AppData\\Local\\Temp", "manifests"),
]
for old, new in replacements:
    body = body.replace(old, new)

front = """# NetBox ↔ EDA Integration

## Technical Design and Implementation Guide

| | |
|---|---|
| **Document ID** | NETBOX-EDA-TD-001 |
| **Version** | 2.0 |
| **Status** | Draft |
| **Classification** | Internal — Lab reference |
| **Last updated** | 2026-07-18 |
| **Repository** | `netbox-eda-lab` |

| Environment (lab) | Value |
|-------------------|-------|
| Kubernetes cluster | `kind-eda-demo-wsl2` |
| NetBox UI | `http://localhost:8081` |
| EDA UI | `https://localhost:9443` |
| Mode A namespace | `clab-3-tier-leaf-spine-dcgw` |
| Mode B namespace | `fabric-dc2` |

**Canonical path:** `docs/NetBox-EDA-Technical-Documentation.md` in this repository.  
**Change log:** [CHANGELOG.md](CHANGELOG.md)

---

## Executive summary

Nokia Event-Driven Automation (EDA) integrates with NetBox through the **EDA NetBox application**, supporting two topology operating models and a decoupled **IPAM allocation** path:

| Model | Direction | `sync.enabled` | Primary use |
|-------|-----------|----------------|-------------|
| **Mode A** — EDA-managed | EDA → NetBox DCIM mirror | `true` | Containerlab / live fabric; NetBox reflects deployed topology |
| **Mode B** — NetBox-managed | NetBox → EDA via `ApplyTopology` | `false` | Planned / greenfield design; NetBox is DCIM source of truth |
| **Allocations** (either mode) | NetBox tagged pools → EDA pools → consumed values back to NetBox | n/a | VLAN, ASN, system IP, management IP, ISL subnets |

**Design rule:** one EDA Kubernetes namespace = one fabric context = one `Instance` CR + one dedicated webhook URL.

This guide covers architecture, prerequisites, step-by-step procedures, Kubernetes manifests, NetBox Django scripts, and lab-validated constraints (including known gaps such as Mode B ASN allocation).

---

## Document conventions

| Convention | Meaning |
|------------|---------|
| **§N** / **§N.M** | Section references (e.g. §5.3 = NetBox prerequisites for Mode B) |
| **Mode A / Mode B** | EDA-managed sync vs NetBox-managed import — see §4 and §5 |
| **EDAManaged** | NetBox tag marking objects created or claimed by EDA |
| **kubectl** | Run from **WSL** against the lab cluster unless noted |
| **Scripts** | `../scripts/` relative to this repo root |
| **Manifests** | `../manifests/` — Kubernetes YAML and secret templates |
| **Pass criteria** | Explicit checks after each procedure block |

**Section numbering:** §4 = Mode A · §5 = Mode B (step number = section number in §5.1 build order) · §6 = IPAM theory · §9 = CR reference · §10 = procedures and test guide · Appendix E = full script source.

---

## Table of contents

### Part I — Foundation

1. [Scope and audience](#1-scope-and-audience)
2. [Definitions and acronyms](#2-definitions-and-acronyms)
3. [Architecture overview](#3-architecture-overview)
   - [3.1 Integration paths](#31-integration-paths-and-namespace-model)
   - [3.2 Namespace bootstrap](#32-namespace-bootstrap-onboarding-prerequisites)

### Part II — Operating Models

4. [Mode A — EDA-managed DCIM sync](#4-mode-a--eda-managed-dcim-sync)
5. [Mode B — NetBox-managed DCIM import](#5-mode-b--netbox-managed-dcim-import)
   - [5.1 Overview and build order](#51-overview)
   - [5.2 EDA namespace and bootstrap](#52-eda-namespace--bootstrap-fabric-dc2)
   - [5.3 NetBox prerequisites](#53-netbox-prerequisites-fabric-dc2)
   - [5.4 Secrets and Instance](#54-secrets--instance-cr-fabric-dc2)
   - [5.5 NetBox DCIM modelling](#55-netbox-dcim-modelling--devices-interfaces-cables)
   - [5.6 ApplyTopology](#56-applytopology-cr)
   - [5.7 Allocation pools](#57-netbox-allocation-pools-fabric-dc2)

### Part III — IPAM and Multi-Fabric Design

6. [Allocations — IPAM pools](#6-allocations--ipam-pools)
7. [Decoupling topology from allocations](#7-decoupling-topology-from-allocations)
8. [Multi-namespace conventions and permissions](#8-multi-namespace-conventions-and-permissions)

### Part IV — Configuration Reference

9. [Configuration reference — CRs and enable steps](#9-configuration-reference--crs-and-enable-steps)

### Part V — Implementation and Validation

10. [Implementation procedures](#10-implementation-procedures)
    - [10.8 Manual test guide](#108-manual-test-guide-with-example-crs-and-scripts)

### Part VI — Operations and Constraints

11. [EDA transactions](#11-eda-transactions)
12. [Constraints and anti-patterns](#12-constraints-and-anti-patterns)

### Part VII — Appendices

13. [Appendices](#13-appendices)
    - [A — Naming](#appendix-a--naming-conventions-production)
    - [B — Django ORM scripts](#appendix-b--django-orm-scripts-lab)
    - [C — Lab file locations](#appendix-c--lab-file-locations)
    - [D — Kubernetes manifests](#appendix-d--example-kubernetes-manifest-files)
    - [E — Script source (full)](#appendix-e--netbox-django-shell-scripts-full-source)
14. [References](#14-references)

### Quick reference — scripts

| Script | Purpose | Appendix |
|--------|---------|----------|
| `nb-seed-eda-catalog.py` | Mode A catalog seed | [E.1](#e1-nb-seed-eda-catalogpy-mode-a) |
| `nb-test-fabric-dc2.py` | Mode B DCIM fabric | [E.2](#e2-nb-test-fabric-dc2py-mode-b) |
| `nb-test-allocation-pools-fabric-dc2.py` | Mode B allocation pools | [E.3](#e3-nb-test-allocation-pools-fabric-dc2py) |
| `nb-test-allocation-pools-clab3tier.py` | Mode A allocation pools | [E.8](#e8-nb-test-allocation-pools-clab3tierpy) |
| `nb-fix-platforms.py` | Mode A post-sync platform fix | [E.4](#e4-nb-fix-platformspy) |
| `nb-run-seed-catalog.sh` | Catalog seed wrapper | [E.7](#e7-nb-run-seed-catalogsh) |
| `setup-allocations-both-namespaces.sh` | Both-fabric allocation setup | — |
| `verify-allocations-both.sh` | Allocation verification | — |
| `run-mode-b-fabric-dc2.sh` | Mode B end-to-end orchestration | §5.1 |

---

"""

# Fix audience table in sec1_2
sec1_2 = sec1_2.replace(
    "| Network architect | 2, 3, 5 |",
    "| Network architect | 3, 4, 5, 7 |",
)
sec1_2 = sec1_2.replace(
    "| EDA operator | 7, 8, 9 |",
    "| EDA operator | 5, 8, 9, 10 |",
)
sec1_2 = sec1_2.replace(
    "| NetBox administrator | 7, 8, 12 (Appendix B) |",
    "| NetBox administrator | 5, 8, 13 (Appendix B) |",
)
sec1_2 = sec1_2.replace(
    "| Automation engineer | 7, 9, 12 (Appendix B) |",
    "| Automation engineer | 5, 9, 10, 13 (Appendix E) |",
)

out = front + sec1_2 + "\n\n---\n\n" + body

# Update appendix C header block to repo layout
out = out.replace(
    "### Appendix C — Lab file locations\n\n**Kubernetes manifests**",
    "### Appendix C — Repository layout\n\n**Kubernetes manifests** (`manifests/`):",
)
out = out.replace(
    "**Helper scripts** (catalog seed, Mode B tests, cleanup) — **full source for primary scripts in [Appendix E](#appendix-e--netbox-django-shell-scripts-full-source)**:\n\n```\n../manifests/\n  nb-seed-eda-catalog.py",
    "**Helper scripts** (`scripts/`) — full source in [Appendix E](#appendix-e--netbox-django-shell-scripts-full-source):\n\n```\nscripts/\n  nb-seed-eda-catalog.py",
)

# Footer
out = re.sub(
    r"\*End of document\..*",
    "*End of document NETBOX-EDA-TD-001 v2.0. Customize namespace names, region/tenant pairs, and NodeProfile names for your deployment.*",
    out,
)

DOC.write_text(out, encoding="utf-8")

# Changelog file
changelog = f"""# Changelog — NetBox ↔ EDA Technical Documentation

Document ID: **NETBOX-EDA-TD-001**

## Version 2.0 (2026-07-18)

- Professional document structure: executive summary, conventions, part-based TOC
- Revision history moved to this file
- Repository-relative paths (`scripts/`, `manifests/`)
- Part I–VII organization without renumbering core sections

## Version 1.47 (2026-07-18)

- Mode A clab allocations (`eda-clab3tier-*`)
- §6.3 ASN/sync gate documented
- §8.1 tag table + verify/setup scripts

## Earlier versions (1.0–1.46)

{revision_table}
"""
CHANGELOG.write_text(changelog, encoding="utf-8")
print(f"Wrote {DOC} ({len(out.splitlines())} lines)")
print(f"Wrote {CHANGELOG}")

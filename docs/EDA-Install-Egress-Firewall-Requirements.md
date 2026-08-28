# Nokia EDA — Internet egress firewall requirements

| | |
|---|---|
| **Document ID** | EDA-INSTALL-FW-001 |
| **Version** | 1.5 |
| **Document owner** | Darren Richards, Cloud & Enterprise |
| **Status** | Draft — for security / network team review |
| **Scope** | Online (non–air-gapped) **install + steady-state operation** of Nokia EDA via `edaadm` + Talos Kubernetes |
| **Last updated** | 2026-08-24 |

---

## Purpose

This document lists **outbound** destinations for installing and **operating** Nokia Event-Driven Automation (EDA) from public sources.

**Audience:** firewall, proxy, and security teams.

**Sources of egress:**

- Installer / `edaadm` host
- Talos Kubernetes nodes
- EDA platform pods (`eda-system`, user namespaces)

> **Use explicit FQDN allowlists — not IP addresses.** IPs rotate. **Avoid wildcard domains** where possible; this document lists **named hosts**. When a pull fails with a new CDN hostname, add that **specific FQDN** from the proxy log (see [§3](#3-dynamic-cdn-and-storage-hosts-log-and-add)).

> **Online production requires permanent egress**, not an install-only window. App Store catalog sync, artifact-server repopulation, and image pulls continue after go-live.

---

## Summary

| List | When |
|------|------|
| **[§2 Mandatory](#2-mandatory-destinations)** | Install **and** steady-state — approve before go-live |
| **[§5 Optional](#5-optional-destinations)** | Only if the feature is enabled. Still list the FQDNs on the firewall/proxy request (they can stay denied until the feature is used) |
| **Exploratory** | Proxy SSL injection — EDA AppStore — [§8](#8-exploratory--corporate-proxy-ssl-certificate-injection-eda-appstore) |

**Air-gapped alternative:** EDA Assets VM (registry + Git + web server mirror). Mirror catalog, artifacts, and images internally; installer and cluster use the **Assets host** FQDN instead of the public internet. Block public egress. See [§2](#2-mandatory-destinations) scope note.

---

## 1. Source systems (change request)

| Source role | Example subnet | Direction |
|-------------|----------------|-----------|
| Installer / `edaadm` host | `<INSTALLER_SUBNET>` | Outbound HTTPS (443) |
| Talos / K8s nodes | `<CLUSTER_SUBNETS>` | Outbound HTTPS (443) |
| Corporate DNS | `<DNS_SERVERS>` | UDP/TCP 53 |
| NTP (if no internal) | `<NTP_SERVERS>` | UDP 123 |

---

## 2. Mandatory destinations

> **Scope — online (non–air-gapped) only.** The FQDNs in §2 apply when the installer, Talos nodes, and EDA pods reach the **public internet** directly or via a corporate proxy. This document gives firewall and proxy teams the full external allowlist for that scenario.
>
> **Air-gapped deployments** do not use this public list. External content is mirrored on the **EDA Assets host** (registry, Git, artifact web server). Installer and cluster egress targets the Assets FQDN on your network — not `github.com`, `ghcr.io`, etc. Configure Assets mirroring per Nokia air-gap guidance; no public egress is required after mirroring is complete.

Outbound **TCP 443** from installer, all cluster nodes, and EDA pods — **permanent** for online operation.

### 2.1 Master allowlist (explicit FQDNs)

| FQDN | Used by | Why mandatory |
|------|---------|---------------|
| `ghcr.io` | kubelet, EDA pods | EDA core (`nokia-eda/core/*`), bundled deps (`ext/*`), **App Store app images**, optional `nokia/srlinux` node images |
| `pkg-containers.githubusercontent.com` | kubelet | GHCR **layer downloads** (manifest on `ghcr.io`, blobs on this host) |
| `registry.k8s.io` | kubelet | Kubernetes system images (CoreDNS, pause, kube-proxy, …) |
| `gcr.io` | kubelet | Some K8s/CNI images still reference this hostname |
| `quay.io` | kubelet | cert-manager / Jetstack and other add-on images (Nokia `edaadm` mirror list) |
| `docker.io` | kubelet | Some CNI/chart images (Nokia `edaadm` mirror list) |
| `github.com` | installer, `appstore-server`, `artifact-server` | **App catalog Git** (`nokia-eda/catalog.git`), YANG/LLM release pages, `edaadm`/kpt clones |
| `objects.githubusercontent.com` | `artifact-server`, installer | Release asset downloads (YANG zip, LLM embeddings tar) |
| `codeload.github.com` | installer | Git archive downloads |
| `raw.githubusercontent.com` | installer | Raw content fetches |
| `api.github.com` | installer, automation | GitHub API (token-based catalog auth) |
| `factory.talos.dev` | installer, new nodes | Talos machine images (`edaadm images`) |

### 2.2 Mandatory — post-install (App Store, catalog, artifacts)

These are **not install-only**. They are required for normal online operation.

| Function | EDA component | Mandatory FQDN |
|----------|---------------|----------------|
| **Application catalog** | `Catalog` CR → `appstore-server`, `appstore-flow` | `github.com` (repo: `nokia-eda/catalog.git`) |
| **App install / upgrade** | App Store → Deployments | `ghcr.io` + `pkg-containers.githubusercontent.com` |
| **YANG models** | `artifact-server` (`ASVR`) — `YANG_REMOTE_URL` | `github.com`, `objects.githubusercontent.com` |
| **SR Linux node images** | NodeProfile / `Artifact` CRs | `ghcr.io` |
| **Platform upgrades / pod restart** | All core pods | `ghcr.io` |

**Catalog CR (default):**

```yaml
spec:
  remoteURL: https://github.com/nokia-eda/catalog.git   # APP_CATALOG
```

**If blocked:** App Store empty or stale, app installs fail, catalog sync errors in `appstore-server` logs.

**Artifact server:** If `ASVR` restarts without reachability to `github.com` / `objects.githubusercontent.com`, YANG and configured artifacts do not repopulate until egress is restored. **Newly added external artifacts** (additional YANG / LLM / schema Artifact CRs that fetch from GitHub) also fail to download until that egress is available.

### 2.3 Platform Git vs application catalog Git

EDA uses **two classes** of Git access:

| Class | Default | Kpt setters / CR | Egress |
|-------|---------|------------------|--------|
| **Platform state repositories** | Internal **Gogs** pod, or an **external Git server** you configure | `GIT_REPO_CHECKPOINT`, `GIT_REPO_APPS`, `GIT_REPO_USER_SETTINGS`, `GIT_REPO_SECURITY`, `GIT_REPO_IDENTITY` | **None** if Gogs is in-cluster; **your external Git FQDN** if you point these at corporate GitLab/Gitea/etc. |
| **Application catalog** | Public GitHub (`APP_CATALOG` / `Catalog.spec.remoteURL`) | `https://github.com/nokia-eda/catalog.git` | **`github.com`** (mandatory for default online install) |

The platform Git server (Gogs or external) holds Config Engine checkpoint, deployed apps metadata, credentials, and identity — cluster-internal or on your network. It does **not** replace the **application catalog** remote URL or **`ghcr.io`** for App Store container images.

### 2.4 Install-time Git repositories (mandatory on installer host)

| Repository | Purpose |
|------------|---------|
| `github.com/nokia-eda/edaadm` | `edaadm` CLI + bundles |
| `github.com/nokia-eda/kpt.git` | EDA kpt packages |
| `github.com/nokia-eda/catalog.git` | Application catalog (also steady-state) |
| `github.com/nokia-eda/connect-k8s-helm-charts.git` | Helm charts package |
| `github.com/nokia-eda/playground` | Playground / kpt packages (`eda-kpt-playground` and related install content) |

---

## 3. Dynamic CDN and storage hosts (log-and-add)

Some registry stacks redirect layer downloads to **dynamically named** CDN or S3 hosts. Nokia/Talos do not publish a fixed list suitable for a one-time allowlist.

| Issue | Policy |
|-------|--------|
| `registry.k8s.io` layer blobs | Often served from `*.s3.dualstack.us-east-1.amazonaws.com` with **per-image bucket names**. Prefer **mirroring `registry.k8s.io` internally** (EDA Assets VM / private registry). If not mirrored, run a test install and **add each S3 hostname** from the proxy deny log. |
| CloudFront | Registry pulls may redirect to a CloudFront distribution — **add the specific hostname** from the proxy deny log. |
| Talos factory CDN | If `factory.talos.dev` downloads fail, capture the blocked hostname from the log and add it explicitly. |
| Registry redirect hosts | Any other hostname seen in the proxy deny log during image pull — add that FQDN explicitly. |

---

## 4. Steady-state matrix (mandatory paths)

| EDA function | Pods | Mandatory external FQDNs |
|--------------|------|------------------------|
| Platform core | `api-server`, `config-engine`, … | `ghcr.io`, `pkg-containers.githubusercontent.com` |
| **App catalog / App Store** | `appstore-server`, `appstore-flow` | `github.com` |
| App workloads | Per-app Deployments | `ghcr.io`, `pkg-containers.githubusercontent.com` |
| Artifacts / YANG | `artifact-server` | `github.com`, `objects.githubusercontent.com` |
| Node images | NodeProfile, `Artifact` | `ghcr.io` |
| Platform state Git | Gogs (default) or external Git | In-cluster Gogs: none; external Git: **your Git server FQDN** |

---

## 5. Optional destinations

Approve **only if the feature is enabled**. Still include these FQDNs on the firewall/proxy allowlist request. Security can **deny** them at go-live; if the feature is turned on later, the hosts are already reviewed.

### 5.1 Ask EDA / Natural Language Query

| Provider | Status | FQDN | Notes |
|----------|--------|------|-------|
| OpenAI | GA | `api.openai.com` | Chat + embeddings caveat (26.4) |
| Google Gemini | Beta | `generativelanguage.googleapis.com` | App Store Gemini app |
| xAI Grok | Beta | `api.x.ai` | App Store xAI app |
| Anthropic | Planned (2026) | `api.anthropic.com` | Add when supported |
| Azure OpenAI | Optional | `<your-resource>.openai.azure.com` | Regional — from Azure portal |
| Corporate LLM gateway | Optional | Per `Provider.spec.endpoint.url` | From `Provider` CR |

**Local embeddings file (if NLQ enabled):** `github.com/nokia-eda/llm-embeddings/releases` via `LLM_DB_REMOTE_URL` — already covered by mandatory GitHub hosts if NLQ is on.

### 5.2 Lab and playground (tools host only)

| FQDN | Purpose |
|------|---------|
| `containerlab.dev` | Containerlab install script |
| `ghcr.io` | `srl-labs/kpt-apply-setters` and other playground images (path-specific) |
| `github.com` | kpt/kubectl/kind/helm release downloads (installer `playground` repo is mandatory — see [§2.4](#24-install-time-git-repositories-mandatory-on-installer-host)) |

### 5.3 Custom overrides (your FQDNs)

| Setting | Document when changed |
|---------|----------------------|
| `APP_CATALOG` | Private or corporate Git host instead of `github.com/nokia-eda/catalog.git` |
| `GIT_REPO_*` / external Git | Corporate GitLab, Gitea, etc. instead of in-cluster Gogs |
| `APP_REGISTRY_MIRROR` | Internal registry URL |
| `YANG_REMOTE_URL` / `LLM_DB_REMOTE_URL` | Non-GitHub mirror |
| `Artifact.spec.remoteFileUrl` | Each ZTP / image source host |
| Keycloak IdP | Corporate SSO FQDN |
| Geo-redundancy peer | Remote fabric VIP TCP 51201 (internal) |

### 5.4 Optional checklist

| Feature | Add to allowlist |
|---------|------------------|
| Ask EDA (OpenAI) | `api.openai.com` |
| Ask EDA (Gemini) | `generativelanguage.googleapis.com` |
| Ask EDA (Grok) | `api.x.ai` |
| Ask EDA (Anthropic, when available) | `api.anthropic.com` |
| Containerlab lab | `containerlab.dev` |
| Enterprise SSO | Corporate IdP FQDN |
| Geo-redundancy | Peer VIP:51201 |

---

## 6. Not required

| Destination | Notes |
|-------------|-------|
| `docs.eda.dev` | Documentation only |
| NetBox / customer DCIM | Inbound integration |
| Device mgmt subnets | Internal southbound |

---

## 7. TLS inspection

If the corporate proxy performs **SSL/TLS interception** (SSL bump, HTTPS decrypt/re-encrypt, forward proxy MITM):

- Registry clients (containerd/CRI-O) may fail unless the proxy CA is trusted on **every Talos node**.
- Prefer **pass-through** (no SSL inspection) for `ghcr.io`, `registry.k8s.io`, `github.com`, and `*.pkg.dev` if policy allows.
- Symptom of MITM issues: `x509: certificate signed by unknown authority` during `crictl pull`, pod `ImagePullBackOff`, catalog sync failures, and empty `ASVR` cache after restart.
- **EDA AppStore catalog and registry sync** can fail independently of node trust — see [§8](#8-exploratory--corporate-proxy-ssl-certificate-injection-eda-appstore).

---

## 8. Exploratory — Corporate proxy SSL certificate injection (EDA AppStore)

> **Status: under investigation / exploratory.**  
> This section documents a lab-validated workaround. It is **not** a Nokia-supported install procedure. Use only after security review; prefer an internal mirror (EDA Assets VM / air-gap) or proxy pass-through where possible.

### 8.1 Problem (generic)

Many enterprises route Internet egress through a **corporate forward proxy** that performs **SSL/TLS interception**: the proxy terminates HTTPS, inspects traffic, and re-encrypts it using a **corporate root or intermediate CA** (examples: Zscaler, Palo Alto SSL decryption, Blue Coat/Symantec, Forcepoint, Cisco Umbrella, etc.).

For Nokia EDA online installs and steady-state operation this creates **two separate trust domains**:

| Layer | Typical trust configuration | Interception impact |
|-------|----------------------------|---------------------|
| **Talos / Kubernetes nodes** | Proxy CA added to node trust store (`edaadm`, Talos machine config) | Image pulls via containerd often work once the CA is trusted |
| **Installer / tools host** | OS or browser trust store includes proxy CA | `edaadm`, `git`, `curl` on the host usually work |
| **EDA platform pods** (`eda-appstore`, `eda-asvr`, `eda-git`, …) | Default container CA bundle (`/etc/ssl/certs/ca-certificates.crt`) — **does not** include corporate proxy CA unless injected | **Catalog Git, Artifact HTTP downloads, and other HTTPS clients can fail** even when nodes and the installer host succeed |

**Reported customer symptom:** EDA core platform installs, but **application catalog sync fails** during or after install (and on periodic refresh in steady-state). Built-in catalogs such as `eda-catalog-builtin-apps` (`https://github.com/nokia-eda/catalog.git`) and lab catalogs (`https://github.com/eda-labs/catalog`) show `CatalogDown` alarms and errors like:

```
tls: failed to verify certificate: x509: certificate signed by unknown authority
```

**Why EDA internal trust bundles do not fix this:** EDA ships `trust-manager` `Bundle` objects (`eda-internal-trust-bundle`, `eda-api-trust-bundle`, etc.) that aggregate **Nokia/EDA mTLS CAs** for in-cluster communication. These are mounted under paths such as `/var/run/eda/tls/internal/trust/` and are **not** used for outbound GitHub HTTPS from `eda-appstore` (catalog Git) or `eda-asvr` (Artifact HTTP downloads from `schema-profiles` / `llm-embeddings`).

**Built-in EDA options today:**

| Option | Scope | Drawback |
|--------|-------|----------|
| `skipTLSVerify: true` on individual `Catalog` / `Registry` CRs | Per catalog or registry object | Disables TLS verification for that object only; must be set per resource; not a global trust-store solution |
| Disable SSL inspection at proxy for install window | Network / security policy | Works but is temporary; re-enable breaks sync on next refresh |
| Trust proxy CA on Talos nodes only | Node OS / containerd | Does **not** propagate to Go HTTPS clients inside `eda-appstore` (catalog Git) or `eda-asvr` (Artifact downloads) |

There is currently **no documented Nokia EDA API** to register an external corporate CA into the AppStore outbound trust store (unlike Talos node CA configuration).

### 8.2 Lab validation — Zscaler example (2026-08-21)

**Environment:** WSL2 `kind-eda-demo-wsl2` cluster, EDA 26.x, Zscaler Internet Security enabled (live SSL interception on `github.com`).

**Observed behaviour:**

1. WSL host: `curl https://github.com` succeeds — Zscaler CA trusted via Windows/WSL store; certificate subject shows `O=Zscaler Inc.`.
2. `eda-appstore` pod: catalog reconciler fails fetching `github.com/nokia-eda/catalog.git` with `x509: certificate signed by unknown authority`.
3. `private-eda-catalog` (already `skipTLSVerify: true`) remained operational.
4. `eda-git` pod: strict TLS to `github.com` still failed (exit code 60). In-cluster Gogs does **not** fetch GitHub; this probe is diagnostic only and is **not** required when platform Git is internal Gogs.
5. `eda-asvr` pod: on **restart**, Artifact cache is dropped and every GitHub Artifact is re-fetched (`nokia-eda/schema-profiles` YANG zips, `nokia-eda/llm-embeddings` tarballs). All fail `x509: certificate signed by unknown authority` (`HTTPDownloadFailed`). Internal Gogs does **not** replace this path. In-cluster artifacts (initcfg, edaboot certs, bootscript) are unrelated to the GitHub fetch.

**Exploratory fix applied (lab only):**

1. Extract the corporate (Zscaler) intermediate and root certificates from the live TLS chain presented to `github.com:443` (or import the customer’s exported proxy CA PEM — preferred for production).
2. Merge those certificates with the `eda-appstore` pod’s existing system CA bundle (`/etc/ssl/certs/ca-certificates.crt`).
3. Store the merged bundle in ConfigMap `eda-external-proxy-trust-bundle` in namespace `eda-system`.
4. Patch Deployments **`eda-appstore` and `eda-asvr`** to mount the bundle and set:
   - `SSL_CERT_FILE=/etc/ssl/certs/external-proxy-trust.pem`
   - `GIT_SSL_CAINFO=/etc/ssl/certs/external-proxy-trust.pem`
5. Roll out both deployments, trigger catalog refresh (`kubectl annotate catalog … refresh-ts=…`), and confirm `eda-asvr` logs no longer show `unknown authority` on Artifact HTTP downloads.

**Result after patch:** `eda-catalog-builtin-apps`, `eda-lab-catalog`, and `cnpi-eda-apps-catalog` returned to `operational: true` with `skipTLSVerify: false`. `ghcr.io` TLS verification from the patched pod also succeeded in lab (Zscaler may bypass some registry domains depending on policy).

**Post-fix validation (2026-08-21):** Application installation from the EDA AppStore was re-tested with Zscaler enabled and completed successfully after the `eda-appstore` trust-bundle patch — confirming the workaround covers the install path, not catalog sync alone.

**Restart test (2026-08-22):** After a cluster / platform restart (lab: kind restart following a laptop reboot), ConfigMap `eda-external-proxy-trust-bundle` **survived**. The `eda-appstore` Deployment was **reconciled back to stock** (no `SSL_CERT_FILE` / `GIT_SSL_CAINFO` / volume). Catalogs `eda-catalog-builtin-apps` and `eda-lab-catalog` returned to `x509: certificate signed by unknown authority`. Re-run `eda-mcp-client/scripts/fix_eda_proxy_ca_trust.sh` — do not set `skipTLSVerify` on builtin catalogs. After re-patch, both catalogs `operational: true`.

**ASVR pod restart (2026-08-24):** `eda-asvr` was **not** in the original AppStore-only patch. Restarting it dropped the Artifact download cache; GitHub YANG/LLM/schema Artifacts all failed `HTTPDownloadFailed` / `x509`. Newly added GitHub Artifact CRs fail the same way until egress and the CA patch are in place. Script now patches `eda-asvr` as well. Same restart caveat: the Deployment patch is lost on reconcile; re-run the script.

**NQL / Ask EDA (2026-08-27):** Same x509 on `eda-api` (OpenAI embeddings) and `eda-ai-engine` (provider pings). Script default targets now include those two Deployments.

**Discord ClusterNotifier (2026-08-28):** `eda-notifier` is a **derived App**. Patching its Deployment with `SSL_CERT_FILE` is reverted in ~3 minutes. Lab workaround: (1) ConfigMap `eda-zscaler-shadow-ca` labeled `eda.nokia.com/shadow-ca=internal` (trust-manager merges into `eda-internal-trust-bundle`); (2) mutating webhook `eda-zscaler-trust-webhook` injects the merged mozilla+Zscaler bundle on **pod CREATE** (pod label `eda.nokia.com/app=eda-notifier`). Confirmed working with Zscaler Internet Security on. Sources: `eda-mcp-client/scripts/zscaler-notifier-trust/` (copy in `netbox-eda-lab/scripts/zscaler-notifier-trust/`). ClusterProvider has no skip-TLS field. Do not put Discord webhook URLs in this document.

A reference script used in lab: `eda-mcp-client/scripts/fix_eda_proxy_ca_trust.sh` (auto-extracts Zscaler chain from GitHub; replace with customer-supplied CA for real deployments). After reboot it also re-applies the notifier shadow CA + webhook.

### 8.3 Known limitations of this approach

| # | Limitation |
|---|------------|
| 1 | **Not Nokia-supported** — manual Deployment patch; may be **overwritten** by EDA platform upgrade or Helm reconcile. |
| 2 | **Core Deployments vs derived Apps** — script patches `eda-appstore`, `eda-asvr`, `eda-api`, `eda-ai-engine`. Derived Apps (e.g. **`eda-notifier`**) cannot keep a Deployment env patch; Discord uses a mutating webhook instead. Other pods (`eda-git`, app install jobs) still use the default CA store unless handled separately. Internal Gogs does not need GitHub TLS; **ASVR does** for GitHub Artifact URLs. |
| 3 | **Node image pulls unchanged** — containerd/CRI-O on Talos nodes still require proxy CA in **node** trust config ([§7](#7-tls-inspection)); this fix does not replace that. |
| 4 | **Per-proxy CA management** — each customer must supply the correct root/intermediate PEM; auto-extraction from a live URL is lab-only and fragile if the proxy presents different chains per destination. |
| 5 | **Certificate rotation** — if the proxy vendor rotates CA material, the ConfigMap must be updated and pods restarted. |
| 6 | **Policy-dependent bypass** — some destinations (e.g. `ghcr.io`) may not be intercepted; others (e.g. `github.com`) are — behaviour varies by proxy rule set, so failures may be **intermittent per domain**. |
| 7 | **`skipTLSVerify` remains the only CR-level knob** — no equivalent of “trusted CA bundle ref” on `Catalog` / `Registry` resources today. |
| 8 | **Security trade-off** — trusting a corporate MITM CA inside the AppStore pod is equivalent to accepting intercepted HTTPS for all destinations that pod contacts; scope accordingly. |

### 8.4 Recommended order of mitigation (for change requests)

1. **Preferred:** Internal mirror / **air-gap** — EDA Assets VM (no outbound GitHub or registry from cluster).
2. **Alternative:** Proxy **pass-through** (no SSL inspection) for mandatory FQDNs in [§2](#2-mandatory-destinations).
3. **Operational workaround:** Temporary disable SSL inspection during install window (customer-reported; not persistent).
4. **Exploratory (this section):** Inject corporate CA into `eda-appstore`, `eda-asvr`, `eda-api`, and `eda-ai-engine` via merged bundle + `SSL_CERT_FILE` / `GIT_SSL_CAINFO`. Derived Apps (Discord notifier) need a Pod mutating webhook, not a Deployment patch.
5. **Last resort per resource:** `skipTLSVerify: true` on specific `Catalog` / `Registry` CRs (accepts any certificate; use only with security approval).

---

## 9. Revision history

| Version | Date | Author | Changes |
|---------|------|--------|---------|
| 1.0 | 2026-07-21 | Darren Richards, Cloud & Enterprise | Initial released version — mandatory and optional egress allowlists for online EDA install and steady-state operation |
| 1.1 | 2026-08-21 | Darren Richards, Cloud & Enterprise | §8 exploratory — corporate proxy SSL injection; EDA AppStore catalog/registry; Zscaler lab workaround, app install re-validated, limitations |
| 1.2 | 2026-08-22 | Darren Richards, Cloud & Enterprise | §8.2 laptop reboot — ConfigMap persists, Deployment patch lost; re-run `fix_eda_proxy_ca_trust.sh` |
| 1.3 | 2026-08-24 | Darren Richards, Cloud & Enterprise | §8.2/8.3 — `eda-asvr` GitHub Artifact re-fetch fails x509 on pod restart; script now patches AppStore **and** ASVR |
| 1.4 | 2026-08-24 | Darren Richards, Cloud & Enterprise | Review comments: new GitHub Artifacts also fail without egress; air-gap first then proxy pass-through; restart test (not laptop reboot) |
| 1.5 | 2026-08-24 | Darren Richards, Cloud & Enterprise | Replace “security packet” with firewall/proxy allowlist request wording |
| 1.6 | 2026-08-28 | Darren Richards, Cloud & Enterprise | §8.2/8.3 — NQL/Ask EDA targets; Discord derived App needs webhook not Deployment patch |

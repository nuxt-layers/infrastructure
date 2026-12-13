# Desktop infrastructure security remediation

Status: source-level remediation candidate. Security and operational acceptance are outstanding.

## Evidence and treatment

Source: Infrastructure-Security-Review.txt supplied by the operator, 13 December 2026, revision 1331103. SHA-256: 4123ccc72d9d505230f97b51091ebf172dd90327ebe5cf0e5d347c3f005d9e7a. Twenty image sections reported 76 critical and 647 high findings under the fixable filters; repeated packages and images are not distinct CVEs. The original evidence remains operator-held.

| Affected image or component | Treatment in fresh preparation |
|---|---|
| Docker CLI 28.5.2 and management host | Select Docker CLI 29.10.2 (including updated plugins); refresh signed Debian package repositories; resolve management base by digest. Verify the copied Go binaries and actual package closure. |
| Three PostgreSQL 18 derivatives | Shared patched Bookworm base; keep PostgreSQL major and exact server package; rebuild gosu 1.20 from verified upstream commit with digest-locked Go 1.27.4; enforce util-linux 2.38.1-5+deb12u4, glibc 2.36-9+deb12u15, zlib 1:1.2.13.dfsg-1+deb12u1 and PAM 1.5.2-6+deb12u3 minimum source-package versions. |
| Coolify PostgreSQL 15 | Preserve its separate control database major version, rebuild gosu using the same upstream commit and update Alpine packages. |
| Coolify | Update native Alpine packages; replace Node 24.22.3 with 24.24.0 on the matching Alpine branch; replace cloudflared with verified 2026.12.0 release binaries, carrying x/net 0.62.0. Preserve the upstream user. |
| CoreDNS | Rebuild 1.15.0 at source commit a6fde3fe339c6ec848447e11cc9796be8c97b4e0 with compress 1.20.2 and x/net 0.62.0, retaining upstream non-root identity. |
| AWS CLI | Select 2.43.6; update Amazon Linux 2023 using signed release repositories; review RPM source-package mapping, including Perl entries. |
| Temporal server and admin tools, NGINX, restic | Preserve service versions and update packages within each original Alpine branch. |
| Valkey | Update signed Debian packages, preserving the selected provider version. |
| Eclipse Temurin ontology runtime | Refresh Ubuntu glibc packages, enforcing 2.39-0ubuntu8.13 or later; preserve Java 21 and Jena. |
| .NET SDK maintenance image | Remove full SDK from the fresh runtime and use checksum-verified PowerShell 7.6.11 LTS on digest-locked Ubuntu 24.04. |
| SeaweedFS, Mailpit, Traefik | No findings under supplied scan filters; retain version selections and reassess actual digest-resolved images. |

These changes do not establish that every reported fix is available in a signed supported distribution repository. In particular, review the Debian 13 gcc-14 source-package finding (14.4.0-3 reported as fixed), and check actual PowerShell dependency versions. Do not import packages from an unsupported distribution or suppress the finding to achieve a pass. CoreDNS and cloudflared pseudoversion associations and Amazon RPM source-package mapping require upstream advisory verification against actual source and package evidence; no scanner suppression is implemented.

## Preparation and evidence

Use install-infrastructure.ps1 -Stage Prepare from the reviewed clean checkout. Preparation resolves upstream immutable manifests; builds seven platform images and nine provider derivatives; records distinct upstream and local runtime locks, build metadata hashes and image identities; and invokes the assessor. It neither replaces running images nor retires an installation. The containerd image store is required; do not switch image stores with an existing installation without separate review. Package indexes are refreshed from signed supported repositories, not fully frozen snapshots: the reviewed result is the exact prepared image, not a promise of byte-identical future rebuilds. Preserve both locks, plan, metadata and images. An interrupted preparation must be reconciled explicitly before replacing its generation.

Reassess without building or pulling with install-infrastructure.ps1 -Stage Assess -PreparedPlan <prepared.json>. Scout records full SARIF, fixable critical/high detail, SPDX inventories and image IDs, with report hashes. The original source images are assessed separately from their patched runtime derivatives. Findings on a build source remain visible for mandatory operator review; the new runtime cannot pass with an unresolved fixable critical/high finding, missing image or scan error; the single approved applicability determination below retains the original finding. Earlier plans are historical only. A successful scan is not approval.

BuildKit requests SBOM and minimum provenance attestations and retains metadata. Inspect actual retained attestations for all sixteen builds; metadata alone does not establish retention, authenticity, signing or independent verification. Record exact evidence against candidate identities. The previous five-image preparation has no retrospective build attestation.

## Privileges and licences

The management host's Docker socket is privileged control-plane authority even without Compose privileged mode. Keep it on the management boundary only, with local-only published ports and an internal persistence network. Do not mount the socket into application containers. CoreDNS retains its non-root identity and the binding capability only; maintenance workers retain read-only roots, dropped capabilities and no-new-privileges. PostgreSQL retains its upstream privilege-drop and volume initialisation semantics; Coolify retains its upstream application user. These are static design checks, not evidence of effective runtime isolation.

Retain upstream notices, including Apache AGE and Jena licences/notices and gosu/CoreDNS build evidence. Review SPDX package inventories for exact licence obligations, unknown licences, binary redistribution and bundled notices, especially copied Docker plugins, Node, cloudflared and PowerShell. An SBOM is not a licence clearance. Record residual CVEs, actual fixed versions, upstream advisories, provenance, privileged execution and compensating controls before explicit operator approval.

## Acceptance

- Build and scan the exact prepared revision, including all provider derivatives; reconcile remaining findings and establish full actual runtime coverage (including optional recovery, processing and acceptance images if enabled).
- Verify retained attestations and review licences, privileges and upstream advisories.
- Verify PostgreSQL 18 extensions, archive/restore, Temporal schema compatibility, management onboarding, DNS/TLS, token renewal, file/object backup and independent recovery under separately authorised verification.
- Destructive retirement and clean installation require the exact plan, successful assessment no more than 24 hours old and explicit operator acceptance. The gate is a workflow guard, not protection from a malicious local administrator. Native Linux production and existing-install specialist upgrades are separate boundaries.

No retirement or installation is authorised by this document. No build, test, scan or CI execution has been performed as part of the repository change.

## Follow-up assessment — 13 December 2026

Revision `3bd297597ae883099f68864977da1da9750beb1d` built all 16 candidates with attestations and completed the 35-reference assessment. Twelve of 20 runtime references reported no fixable critical/high findings; eight were blocked by 56 high-severity package/advisory associations and zero fixable critical findings. All four PostgreSQL 18 images passed the screening, as did the Coolify PostgreSQL 15, Valkey, AWS CLI, PowerShell maintenance and ontology derivatives. This is not complete security acceptance.

| Blocked runtime | Source treatment |
|---|---|
| Docker CLI and management (2 each) | Rebuild Buildx 0.39.1 and Compose 5.8.1 from verified release commits with go-archive 0.3.3 and x/net 0.62.0 respectively. Use the same patched CLI provider for management and direct helper execution. |
| CoreDNS (11) | All reported fixed releases precede 1.15.0. Build the upstream entrypoint against the authenticated v1.15.0 module, retain actual module metadata and the previous dependency patches. Do not falsify the module version. |
| Coolify (18), Restic (8), Temporal admin/server (5 each), NGINX (5) | Move the complete affected Alpine 3.24 runtime to signed 3.25 stable main/community repositories with explicit package floors for musl, BusyBox, OpenSSH, Git and Git LFS wherever installed. No edge or mixed-branch packages. Rebuild Git LFS 3.8.1 with x/net 0.62.0. |

Alpine 3.24 retains main support but community support ended with 3.25 (released 3 December). See https://www.alpinelinux.org/releases/ and https://www.alpinelinux.org/posts/alpine-3.25.0-released/. The affected package floors are available in 3.25; verify actual resolution and compatibility locally. Coolify's PHP and runtime compatibility with the full branch upgrade requires functional acceptance. The other remediated provider selections and PostgreSQL major/version and extensions remain unchanged.

### Approved applicability decision

Scout attributed CVE-2020-24356 to `/usr/local/bin/cloudflared` (0.0.0-20261203143229-735442ba3f83+dirty). The previous Dockerfile already installs the hash-verified 2026.12.0 Linux release. Cloudflare's own advisory https://github.com/cloudflare/cloudflared/security/advisories/GHSA-hgwp-4vp4-qmm2 limits the issue to Windows versions before 2020.8.1. The owner approved the exact applicability determination on 13 December 2026. The reviewed policy is `desktop/security/cloudflared-applicability.json`. The unfiltered fixable report, full SARIF and SPDX remain intact. Only when the original fixable report contains exactly the single approved package/advisory at the approved location, the Linux architecture and exact upstream release SHA-256 are verified by copying the binary from a non-running temporary container, and its platform OCI manifest matches Scout's reported digest, generate an image- and package-scoped OpenVEX `not_affected` statement. A second Scout invocation must return zero using only that local statement; the summary preserves the original exit code 2 and the effective exit code 0 as `reviewed-not-affected`. Both reports and the VEX statement are hashed; the installation and retirement gates independently re-establish the binary, policy, manifest and document evidence. Additional findings, unrecognised scanner formats, changed packages or binaries, missing evidence or scanner failure block. No registry exceptions, generic CVE ignore list, or automatic coverage of future cloudflared releases.

Build output is plain, candidate preparation checkpoints are validated against the same revision and inputs, and assessment progress, timeouts and per-image checkpoints are implemented. The new scope is 17 built candidates (seven platform and ten provider derivatives), 36 assessed references and 20 runtime references. The upstream Docker CLI becomes a build source, its new derivative a runtime. No tests, builds, scans or CI were executed for this repository change. The exact Scout VEX matching and temporary-container manifest evidence path require verification on the next local preparation. Local build, assessment, retained attestations, licence review, compatibility and all operational/recovery verification remain required.

### Coolify repository migration correction — 13 December 2026

Local preparation of `db6a070` exported 14 of 17 candidates before the Coolify build failed: its upstream `nginx@nginx` world dependency could not resolve after the Alpine repository list was replaced. Git LFS compilation was cancelled by BuildKit, not independently shown to fail. No assessment started. The upstream Coolify v4.7.10 production Dockerfile installs NGINX 1.31.10-r1 from its separately signed official NGINX mainline repository and retains the vendor tag. Preserve that exact upstream NGINX repository and signing key; migrate only Alpine distribution repositories to 3.25. Do not use `apk upgrade --available` for Coolify, as that resets version constraints and can replace or downgrade vendor packages. Require the NGINX vendor tag and version floor, the resulting Alpine release, and retain package, world and repository evidence. Verify NGINX and PHP executable loading during the build. The NGINX vendor repository remains the v3.24-targeted repository: a v3.25 vendor package repository was not independently established. This narrow vendor-specific compatibility decision does not enable Alpine 3.24 main/community or unsigned packages; verify the actual resulting binary/library compatibility and functional operation before acceptance. All existing security assessment gates remain unchanged. A new source revision requires a new generation; retain the interrupted generation as historical evidence.

### Residual assessment — 13 December 2026

The operator's `Remaining-Security-Findings.txt` for revision `bebcf68a3b036c641ffab8acea6484eb6d3d735e` reports 36 assessed references: 17 of 20 runtime references had no fixable critical/high findings, three were blocked (four high associations, three distinct advisories), and 16 upstream build-source references had fixable findings. All prepared candidates were present. No operational acceptance follows from this screening.

| Residual runtime finding | Source treatment |
|---|---|
| Coolify Git LFS — CVE-2026-116591 | Pin `github.com/klauspost/compress` v1.20.2 alongside the existing x/net v0.62.0 patch; require both versions in the compiled binary's actual Go module metadata. See https://pkg.go.dev/vuln/GO-2026-6865. |
| Docker CLI provider and management — CVE-2025-15558 | The checked-out Compose v5.8.1 source was compiled with a v5.0.0 pseudoversion in Go module metadata. The advisory affects Windows and Compose before v5.1.0. Build the authentic v5.8.1 module directly from a separate build module, preserving upstream requirements/exclusions and the network patch; require actual Compose v5.8.1, Docker CLI v29.10.1 and x/net v0.62.0 metadata. Management consumes the same rebuilt provider. See https://pkg.go.dev/vuln/GO-2026-4610. No new applicability exception. |
| Coolify cloudflared — CVE-2020-24356 | Retain the existing approved exact Linux-binary applicability procedure. Correct the raw-report grammar check to recognise both `1 vulnerability` and `1 vulnerabilities`; all package, path, platform, manifest and binary checks and the independent VEX-aware scan remain mandatory. |

The new revision requires fresh preparation and assessment. The 16 build-source findings remain subject to review, including build-time exposure; no global exclusion or reduction of scan coverage is introduced. No build, scan, test, deployment or CI execution has been performed for this correction. The exact compiled metadata, scanner recognition, OpenVEX behaviour, licence review and functional operation must be verified locally before retirement or installation.

# Desktop infrastructure security remediation

Status: evidence collection and build-attestation preparation only. Not an accepted security baseline.

## Known findings at revision 1331103

The detailed Docker Scout report is required to identify affected packages, their installed and fixed versions, image layers and the appropriate upstream remediation. Do not replace dependencies merely on the basis of aggregate severity counts.

The management host copies Docker CLI binaries and plugins and previously used an unpinned Debian base. Fresh preparation now resolves that base into the image lock; legacy reconciliation still requires separate review. Its Docker socket is privileged control-plane authority, even without Compose privileged mode. The database images depend on the same PostgreSQL 18 Debian variant and matching extension headers. Preserve the major release, extension compatibility, archive and restore facilities, and independent recovery custody.

## Evidence collection

Use the existing prepared.json from the affected revision with scripts/assess-desktop-security.ps1. The script never pulls, builds, runs or retires images. It resolves local identities from the prepared plan and immutable image lock, includes the direct PostgreSQL 18 base, and requests local Scout analysis only. Missing images and scanner errors are explicit blockers. Reports are written to a new timestamped directory outside disposable installation state by default. Keep the original reports and their recorded hashes.

Review the full SARIF results, not only fixable critical/high findings. Review SPDX inventories for exact licence obligations, unknown licences, bundled notices and dependencies not detected by the scanner. Record affected source, upstream advisory, selected fix or removal, compatibility implications and subsequent scan evidence for each finding. Do not suppress findings merely to meet a numerical threshold.

BuildKit metadata and requested attestations are not proof that the attestations are present, signed or independently verified. Inspect the actual retained attestations against the final image identities before acceptance. The existing five-image prepared plan has no retrospective build attestation. New preparation builds and assesses the ontology derivative before installation; installation reuses that prepared image. Apache AGE and Jena licence and notice files are retained in their derivative images.

## Remaining acceptance requirements

- Obtain and review the original detailed CVE report; resolve fixable critical/high findings at source wherever practicable.
- Confirm complete runtime closure, including any other images invoked by installation, maintenance, recovery or the approved configuration.
- Pin and review base images and the relevant build/runtime dependencies. Verify PostgreSQL 18, extension and recovery compatibility.
- Review control-plane authority, root execution, mounts, capabilities, network boundaries and licence obligations. Retain necessary privileges only with explicit justification.
- Verify actual SBOM and provenance attestations and preserve evidence tied to the final candidate.
- Verify the prepared-plan and assessment gate before destructive retirement and clean installation. It requires explicit operator security review acceptance and successful assessment within 24 hours; no generic residual-risk switch may waive the automated check. It is an operator workflow guard, not protection against a malicious local Docker administrator. Legacy specialist reconciliation and production remain separate boundaries.
- Perform separately authorised verification, including negative security, provider functionality and independent recovery.

No retirement or installation is authorised by this document or a successful Scout scan.

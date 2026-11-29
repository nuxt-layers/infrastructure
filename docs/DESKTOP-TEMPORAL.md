# Authenticated Desktop Temporal

The Desktop H2 overlay reuses the existing H1 database isolation and H2 fixture protocol: mutual TLS, an isolated JWKS endpoint, signed expiring JWTs and namespace permission claims. It preserves the application and Temporal persistence volumes. The authority private keys are held only in the protected Windows configuration; only server leaves and the public JWKS are mounted into the runtime.

Use a reviewed TEMPORAL_ADMIN_IMAGE digest containing the Temporal CLI and a POSIX shell. Run start-development.ps1 with -ImageLock to configure authenticated transport before publishing the new frontend. Existing unauthenticated development can be switched using the same command with explicit local residual-risk approval; it recreates the Temporal service, not its database. No plaintext fallback after the enabled marker exists. Startup verifies the default namespace with an expiring system-admin JWT and mTLS.

    .\scripts\new-desktop-temporal-consumer.ps1 -Owner scheduler -Role Worker
    .\scripts\new-desktop-temporal-consumer.ps1 -Owner scheduler -Role Reader
    .\scripts\refresh-desktop-temporal-tokens.ps1

The host receives only the chosen consumer directory. It loads the CA, client certificate, private key and current token file into its trusted Temporal adapter; it must reload the token before expiry. The local maintenance task refreshes declared tokens every 15 minutes; the JWT lifetime is 60 minutes. The operator signs fixed permissions only; no system-admin token is issued to consumers. Application authorisation and task queue boundaries remain source-owner responsibilities. Local certificates are 30-day leaves and 365-day CA; expiry is refused rather than silently falling back. Credential health is observed by maintenance. Controlled leaf renewal and authority/JWT signer replacement are implemented by rotate-desktop-temporal-security.ps1. Stop dependent consumers and preserve a separately protected recovery copy first; authority rotation invalidates existing trust and tokens. Reconnect consumers with updated files. The operation preserves prior credentials for explicit recovery, refuses an incomplete rotation on ordinary startup, and verifies authenticated default namespace after restart. Retire old credentials after acceptance; no automatic destructive rollback or production PKI is claimed.

Owner acceptance: run the existing disposable H2 suite and verify actual Desktop transport rejects plaintext, untrusted/missing certificates, invalid/expired JWTs and cross-namespace operations, while scoped workers execute successfully. Verify credential refresh and restart, including TLS expiry. CLI reference: https://docs.temporal.io/cli/operator.

## Controlled renewal

    .\\scripts\\get-desktop-credential-health.ps1
    .\\scripts\\rotate-desktop-temporal-security.ps1 -Scope Leaves -AcceptTemporalRestart
    .\\scripts\\rotate-desktop-temporal-security.ps1 -Scope Authority -AcceptTemporalRestart -AcceptTrustChange

Authority replacement is the emergency local trust reset, not selective immediate JWT revocation. Removed credentials must also be removed from the operator-approved consumer registry before issuance resumes; individual tokens otherwise expire in at most 60 minutes. Keep workers stopped until the new trust and permission checks pass.

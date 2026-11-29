# Authenticated Desktop Temporal

The Desktop H2 overlay reuses the existing H1 database isolation and H2 fixture protocol: mutual TLS, an isolated JWKS endpoint, signed expiring JWTs and namespace permission claims. It preserves the application and Temporal persistence volumes. The authority private keys are held only in the protected Windows configuration; only server leaves and the public JWKS are mounted into the runtime.

Use a reviewed TEMPORAL_ADMIN_IMAGE digest containing the Temporal CLI and a POSIX shell. Run start-development.ps1 with -ImageLock to configure authenticated transport before publishing the new frontend. Existing unauthenticated development can be switched using the same command with explicit local residual-risk approval; it recreates the Temporal service, not its database. No plaintext fallback after the enabled marker exists. Startup verifies the default namespace with an expiring system-admin JWT and mTLS.

    .\scripts\new-desktop-temporal-consumer.ps1 -Owner scheduler -Role Worker
    .\scripts\new-desktop-temporal-consumer.ps1 -Owner scheduler -Role Reader
    .\scripts\refresh-desktop-temporal-tokens.ps1

The host receives only the chosen consumer directory. It loads the CA, client certificate, private key and current token file into its trusted Temporal adapter; it must reload the token before expiry. The local maintenance task refreshes declared tokens every 15 minutes; the JWT lifetime is 60 minutes. The operator signs fixed permissions only; no system-admin token is issued to consumers. Application authorisation and task queue boundaries remain source-owner responsibilities. Local certificates are 30-day leaves and 365-day CA; expiry is refused rather than silently falling back. Certificate renewal/issuer rotation and emergency revocation still require a controlled operator procedure; no production PKI is claimed.

Owner acceptance: run the existing disposable H2 suite and verify actual Desktop transport rejects plaintext, untrusted/missing certificates, invalid/expired JWTs and cross-namespace operations, while scoped workers execute successfully. Verify credential refresh and restart, including TLS expiry. CLI reference: https://docs.temporal.io/cli/operator.

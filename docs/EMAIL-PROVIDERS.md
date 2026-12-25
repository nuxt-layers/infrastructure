# Email infrastructure — provider selection and activation

| Environment | Transport | Activation |
|---|---|---|
| Docker Desktop | Mailpit, SMTP 1025; authenticated inspection at https://mailpit.development.test | Default synthetic-only; no external relay or real recipient data |
| Isolated Linux acceptance | Mailpit, local SMTP 1025 and restricted inspection UI/API 8025 | Separate legacy acceptance profile |
| Explicit live acceptance | Zoho CPaaS transactional email, separate scoped test credentials, approved senders and fixed recipient allowlist | Disabled by default; separate owner approval and Mailer live-mode acceptance |
| Production VPS | Zoho CPaaS transactional email, production-only credentials and verified sender domains | Disabled until provider assurance, account configuration, deployment and Mailer acceptance |
| Business correspondence | Existing Zoho Mail mailboxes | Outside infrastructure transport and Mailer; no mailbox server provisioned |

Zoho CPaaS (formerly ZeptoMail) is the approved reference provider, not a mandatory application dependency. The host composes Mailer through its provider-neutral contract. Infrastructure supplies approved network routes, protected credentials and provider configuration; Mailer owns submission, retries, qualified evidence and dispatch state. Infrastructure alerts may use an explicitly approved, separately scoped transactional route without depending on application availability; no live alert sender is configured here.

## Operator configuration and security

- Keep Mailpit in the development profile; never deploy it in production or configure it to relay externally. Preserve the SMTP consumer endpoint and existing data; the assessed Desktop profile isolates the inspection UI behind authenticated HTTPS.
- Establish actual Zoho subscription entitlement, data region, approved SMTP hostname and supported authentication using the account console and current provider documentation. No hostname, subscription, credential or quota is assumed. Record provider assurance and processing terms, data region, encryption, breach and deletion evidence under ADR-0014. Obtain approval before expenditure.
- Configure authenticated SMTP submission on TCP 587 with mandatory STARTTLS, TLS 1.2 or later and certificate/hostname verification; deny plaintext downgrade. Verify the selected VPS supplier's actual egress and restrict outbound connections to approved provider routes. No inbound SMTP or internet-facing mail server required.
- Verify sender-domain ownership, SPF, DKIM and DMARC alignment and provider sender policy. Keep live acceptance and production credentials separate from each other and from business mailbox credentials. Store secrets in protected host/Coolify facilities; no credentials in Git, examples, command-line arguments, logs or client bundles. Rotate and revoke independently.
- Default to synthetic transport. Live acceptance is a separately approved profile with fixed recipient and sender allowlists and bounded rate/volume; the consuming Mailer must reject disallowed or ambiguous routes before submission. No implicit fallback from Mailpit to external SMTP. Do not activate credentials merely because a provider is selected.
- Confirm supported delivery, bounce, complaint and quota evidence, callback authentication and correlation; expose only necessary authenticated callbacks behind protected ingress where required. SMTP acceptance alone is not delivery. Mailer owns interpretation and uncertain-outcome recovery. Verify SMTPUTF8 capability where internationalised addresses are needed.
- Provider-specific account details are operator-owned configuration, not application code. Record route/credential identifiers and qualified readiness without secret contents. Missing, stale or failed evidence is not readiness.

## Acceptance

ML-01 remains the mandatory synthetic Mailpit integration gate. ML-LIVE-01 applies only before an explicitly authorised live profile or production route is enabled. Record approved entitlement, region, terms and sender DNS; verify TLS and certificate failure, disabled-route and recipient rejection, credential isolation and rotation, authorised delivery, temporary/permanent/ambiguous SMTP outcomes, authenticated correlated provider evidence, throttling and Unicode. Confirm independent synthetic operation with external relay denied and production without Mailpit. Verify actual egress policy and no unauthorised delivery. Do not run a live probe, send mail, purchase credits or modify DNS without explicit approval.

Incorporate this profile into the shared development/production baseline and non-destructive installation upgrade procedure. No new container, account configuration, paid activation or live acceptance is delivered by this document.

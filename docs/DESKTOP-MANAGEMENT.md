# Desktop management provisioning

The management project is independent of the application project and native Debian. Its SSH host has Docker daemon authority; treat Coolify administrators as workstation infrastructure administrators. Never connect untrusted workloads or expose management ports publicly.

Copy desktop/images.example.json to a protected local path, fill in reviewed immutable image references for Coolify v4.7.9, PostgreSQL 15, Redis 7 and Docker CLI (with ssh-keygen). Run from PowerShell 7:

    .\scripts\start-desktop-management.ps1 -ImageLock <local-lock-path> -AcceptManagementAuthority

Credentials are generated once in the restricted local management directory. Partial provisioning is a reconciliation case, not a reason to delete volumes or generate replacement credentials. The private management key is operator-only. Register it in Coolify using its local onboarding UI and use management-host:22 as the SSH destination; verify its host fingerprint against the provisioning output. Do not enable Coolify's automatic public proxy or ACME configuration.

The management services use persistent volumes and restart unless stopped. This candidate does not yet automate Coolify application registration, proxy setup or protocol acceptance. No production readiness is claimed.

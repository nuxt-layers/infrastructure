# Desktop management provisioning

The management project is independent of the application project and native Debian. Its SSH host has Docker daemon authority; treat Coolify administrators as workstation infrastructure administrators. Never connect untrusted workloads or expose management ports publicly.

Copy desktop/images.example.json to a protected local path, fill in reviewed immutable image references for Coolify v4.7.9, PostgreSQL 15, Redis 7 and Docker CLI (with ssh-keygen). Run from PowerShell 7:

    .\scripts\start-desktop-management.ps1 -ImageLock <local-lock-path> -AcceptManagementAuthority

Credentials are generated once in the restricted local management directory. Partial provisioning is a reconciliation case, not a reason to delete volumes or generate replacement credentials. The private management key is operator-only. Complete initial local administrator onboarding, enable API access and use register-desktop-coolify-host.ps1 with a team token and verified SSH host fingerprint. The script registers management-host:22 and requests non-installing validation. Do not enable Coolify's automatic public proxy or ACME configuration.

The management services use persistent volumes and restart unless stopped. Management host registration is scripted; real application deployment, daemon bind-path compatibility and proxy-disable evidence remain owner acceptance gates. The pinned production-mode Coolify does not apply its upstream development-only host-volume path translation. No production readiness is claimed.

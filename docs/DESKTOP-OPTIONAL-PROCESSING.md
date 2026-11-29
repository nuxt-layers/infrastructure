# On-demand processing and operational controls

The processing dispatcher runs reviewed immutable tool images without networking, daemon access or privileged execution. Supply an image lock with CLAMAV_IMAGE, VIPS_IMAGE, FFMPEG_IMAGE, TESSERACT_IMAGE and LIBREOFFICE_IMAGE. Images must contain the documented executable and permit non-root access to input/output mounts. Input is one bounded file, output is an independent empty directory. ClamAV requires separately maintained current signatures; nonzero exit is not a clean scan. Image and media metadata are emitted on stdout. OCR and PDF conversion write to the output directory. These are infrastructure operations, not business-facing capability contracts.

Register the interactive-user monitoring task with register-desktop-monitor.ps1. It samples every five minutes, records redacted local status and reports failures through Windows Task Scheduler. It does not establish business readiness or send remote alerts. Docker Desktop must be running.

For Coolify, complete initial administrator onboarding locally, verify the management SSH host fingerprint, import the protected management private key through the administrator interface, and create a scoped API token. invoke-desktop-coolify-registration.ps1 accepts the resulting key UUID and token as a SecureString. It registers the fixed management host without automatic validation or proxy startup; verify the host and deployment policy explicitly. API compatibility with the selected Coolify image remains owner acceptance work. No unrestricted application deployment or public port opening is authorised.

No changes to native Debian. No tests or builds executed by the assistant.

# On-demand processing and operational controls

The processing dispatcher runs reviewed immutable tool images without networking, daemon access or privileged execution. Supply an image lock with CLAMAV_IMAGE, VIPS_IMAGE, FFMPEG_IMAGE, TESSERACT_IMAGE and LIBREOFFICE_IMAGE. Images must contain the documented executable and permit non-root access to input/output mounts. Input is one bounded file, output is an independent empty directory. ClamAV requires separately maintained current signatures; nonzero exit is not a clean scan. Image and media metadata are emitted on stdout. OCR and PDF conversion write to the output directory. These are infrastructure operations, not business-facing capability contracts.

Register the interactive-user monitoring task with register-desktop-monitor.ps1. It samples every five minutes, records redacted local status and reports failures through Windows Task Scheduler. It does not establish business readiness or send remote alerts. Docker Desktop must be running.

For Coolify, use the pinned host registration and fixed deployment probe in [Desktop quickstart](DESKTOP-QUICKSTART.md). The older key-UUID registration script is superseded.

No changes to native Debian. No tests or builds executed by the assistant.

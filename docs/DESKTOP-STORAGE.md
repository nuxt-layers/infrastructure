# Desktop owner-scoped object storage

Use `new-desktop-object-owner.ps1` with a reviewed image lock and `-AcceptObjectRestart`; see [public connection contract](../CONTRACT.md). Earlier storage-owner credentials and buckets must be preserved, not reissued automatically. The former Node-based provisioning path is superseded by the unified scoped object-owner lifecycle. Independent cross-bucket denial acceptance is required before use.

# Desktop owner-scoped object storage

Use new-desktop-storage-owner.ps1 -Owner <lowercase-hyphenated-owner> -ConfirmStorageMaintenance after the development backend is provisioned and storage consumers are stopped. The operator identity creates a new bucket; each consumer receives independent credentials limited to Read, Write and List for that bucket, with no Admin or global actions. The script updates the existing protected configuration, restarts only SeaweedFS, and verifies signed scoped operations and anonymous/unscoped denial. Runtime connection settings follow desktop/contracts/storage-owner.schema.json.

Supply only runtime.json to the appropriate trusted server-side host. The previous-s3.json file contains operator and other owner secrets and must remain operator-only; it is retained for reconciliation and must never be distributed. Do not treat a partially provisioned owner as ready. Reconcile existing identities and buckets explicitly without deleting business data or automatically regenerating keys. The denial check against an unscoped name supplements, but does not replace, the existing two-bucket isolation acceptance fixture. No real data or credentials are to be sent outside the workstation. HTTP is local loopback only, not production transport.

Existing storage data and named volumes are preserved. No independent backup guarantee is implied.

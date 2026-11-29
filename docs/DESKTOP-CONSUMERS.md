# Desktop consumer provisioning

Run new-desktop-database-owner.ps1 -Owner <lowercase_owner_identifier> after starting the development backend. The operation uses the existing operator provisioning SQL, generates distinct SCRAM login secrets and writes separate migration, runtime and diagnostic connection files under the protected development owners directory. Never supply all three to a runtime process. Bootstrap access is operator-only. The JSON schema in desktop/contracts describes the server-side connection shape; no Nuxt or shared ORM dependency is introduced.

The owner creates its tables, explicit grants, RLS policies and migrations. No blanket table permissions are supplied. Role creation is not proof of data isolation; verify connection identity, cross-owner denial, migration restrictions and tenant checks before declaring a resource ready. Partial provisioning must be reconciled, not retried by deleting files or roles. Do not print credentials or commit connection files.

For isolated external API/fault acceptance use start-desktop-acceptance.ps1 -ImageLock <local-lock>. WIREMOCK_IMAGE and TOXIPROXY_IMAGE must be reviewed digest references. Direct synthetic API: http://127.0.0.1:18080/fixture/health; fault-proxied endpoint: http://127.0.0.1:18081/fixture/health; operator-only fault control: http://127.0.0.1:18474. Stop with -Stop. No live service credentials or real customer data.

Neither fixture is a core service or an automatic restart workload. No production acceptance implied.

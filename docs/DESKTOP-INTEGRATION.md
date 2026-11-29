# Desktop integration procedures

## Coolify

Enable local API access and create a team-scoped token with the minimum server/key write and validation rights. Confirm the management SSH fingerprint printed by start-desktop-management. Then:

    .\scripts\register-desktop-coolify-host.ps1 -ApiToken (Read-Host -AsSecureString) -ExpectedHostFingerprint SHA256:<fingerprint> -AcceptManagementAuthority

The API target is fixed loopback and redirects are forbidden. The operation persists resource identifiers, requests no installation or proxy start, and refuses ambiguous pre-existing resources. Confirm the server validation result in the UI; an asynchronous acknowledgement is not proof of a usable server. Run deploy-desktop-coolify-probe.ps1 to exercise the fixed synthetic loopback deployment and verify the actual daemon bind path before deploying application workloads. The initial administrator/token bootstrap remains an explicit local security decision. API references: https://coolify.io/docs/api/endpoints/servers/create-server and https://coolify.io/docs/api/endpoints/private-keys/create-private-key.

## Object storage

Add a reviewed AWS_CLI_IMAGE digest to the image lock. Allocate one dedicated local bucket and scoped credentials:

    .\scripts\new-desktop-object-owner.ps1 -Owner storage -ImageLock <reviewed-lock> -AcceptObjectRestart

The protected connection file is under development/object-owners/storage; it is not a public browser credential. No global Admin permissions are supplied. The operator creates buckets separately. Restart briefly interrupts the object store, not the database or Temporal. Verify cross-bucket denials and Storage adapter semantics before use. Scope syntax: https://github.com/seaweedfs/seaweedfs/blob/master/weed/command/s3.go.

## Ontology

    .\scripts\prepare-desktop-ontology.ps1 -ImageLock <reviewed-lock> -JenaArchive <verified-archive>
    .\scripts\invoke-desktop-ontology.ps1 -ImageLock <reviewed-lock> -InputDirectory <owner-input>

The prepared image avoids repeatedly unpacking Jena. It remains a bounded, network-disabled per-invocation tool with no general SPARQL or authoritative ontology store. The old explicit archive invocation remains supported.

## Independent database restoration

    .\scripts\restore-desktop-database.ps1 -Scope Application -RestoreId app-drill
    .\scripts\restore-desktop-database.ps1 -Scope Temporal -RestoreId temporal-drill

The command recovers to a consistent backup snapshot in an independent named volume and network-disabled container with no published ports. It verifies PostgreSQL leaves recovery, not source-owner logical correctness. No live database is modified. Explicit cleanup only after verification. Same-machine copies do not demonstrate disaster recovery.

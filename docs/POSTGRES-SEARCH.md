# Application PostgreSQL search provisioning

## Provision and ownership

One application PostgreSQL 18 image supplies the search primitives in all environments. The Temporal and Coolify control databases, AGE, PGMQ, pg_cron, object storage and existing backup schedules are unchanged. This is an infrastructure candidate, not a release or live installation. No additional search engine, embedding service, model download or mandatory artefact dependency is introduced.

| Facility | Candidate | Upstream evidence |
|---|---|---|
| PostgreSQL, native FTS, pg_trgm, unaccent | existing pinned PostgreSQL 18 Debian image; PostgreSQL licence | [PG18 documentation](https://www.postgresql.org/docs/18/textsearch.html), [contrib](https://www.postgresql.org/docs/18/contrib.html) |
| ICU | build with ICU and verify actual locale/collation data; Unicode/ICU licence | [PG18 collation](https://www.postgresql.org/docs/18/collation.html), [ICU licence](https://github.com/unicode-org/icu/blob/main/LICENSE) |
| pg_textsearch | 1.5.1, fa142d049d08eac45a263f5abc250c8877ae076e; PostgreSQL licence | [tagged source](https://github.com/timescale/pg_textsearch/tree/v1.5.1) |
| pgvector | 0.8.7, f37c13f68b57d2c3472b2214fbcff699d6d34876; PostgreSQL licence | [tagged source](https://github.com/pgvector/pgvector/tree/v0.8.7), [security release](https://www.postgresql.org/about/news/pgvector-087-released-3392/) |
| Node | architecture-approved runtime with full ICU | [Node internationalisation](https://nodejs.org/api/intl.html) |

Tag-to-commit and source licence checks were performed for both third-party search extensions. The BM25 commit has upstream GitHub verified signature metadata; vector's commit is unsigned/unverified by GitHub, so immutable SHA comparison is identity checking, not signature assurance. Retain the 0.8 patch series to minimise upgrade scope; 0.8.2 has CVE-2026-103484. No new PostgreSQL major or optional pg_durable compaction dependency is selected. Use existing inline/manual BM25 maintenance, not background pg_durable mode.

The image builds extensions and includes their licence files. PostgreSQL supplies the contrib SQL, dictionaries and ICU-enabled binaries. An image digest does not establish the apt dependency closure: the existing mutable build repositories, actual runtime package manifest, bundled notices, dependency licences, platform/ABI, vulnerability scan and reproducible build evidence remain release gates. Debian and the existing toolchain include system components with their own licences; do not represent the entire OS as permissively licensed. If the governing policy requires an exclusively permissive transitive closure including OS/toolchain, resolve that conflict explicitly before release. No new non-permissive search provider is introduced.

Owners choose explicit BCP 47 language handling, PostgreSQL text configurations, tokenisation, normalisation, accent rules, vectors, dimensions, indexes and ranking; retain original text and identifiers. ICU collation is not language-specific stemming or universal segmentation. Use Node Intl.Segmenter as appropriate; language-specific dictionary coverage and quality, including CJK and Thai, need measured acceptance. Never silently change the existing database default collation or globally strip accents. Configure owner-local text-search dictionaries/configurations and explicit locale-sensitive operations. PostgreSQL unaccent rules are an optional projection, not canonical identity equivalence.

## Existing installation reconciliation

1. Inventory actual application database server, extension versions, image ID, collation versions, index ownership, storage and backup state. Review the existing [upgrade procedure](POSTGRES-UPGRADE.md). Take and restore-test an independent backup with the matching old image before altering an existing volume. Quiesce affected search and migrations, particularly vector usage while an affected release is installed.
2. Build the reviewed application image using postgres/Dockerfile and the existing pinned inputs. Fresh application databases use the existing entrypoint, including vector and unaccent; no existing data volume is reset. For existing installations explicitly replace only the application image. Use the existing Compose project, environment, networks, credentials and volumes. On Docker Desktop with pgBackRest enabled rebuild the application derivative from the new application image with the exact recorded pgBackRest package; keep the backup overlay and secret/repository mounts active. Do not replace or rebuild the Temporal derivative merely for search. The normal start script reuses local tags; it is not a rebuild or version reconciliation procedure. For Debian/Coolify local use the reviewed local image; for production use the reviewed immutable published image under APP_POSTGRES_IMAGE. Recreate only postgres-app using the actual deployment operator and existing manifests/overlays, after approval; never use down -v. Retain the old image for rollback.
3. For an existing vector 0.8.2 installation apply postgres/migrations/004-upgrade-vector-0.8.7.sql as the database migration operator after the rehearsal; other baselines require an explicitly reviewed path. Do not automatically downgrade or upgrade unrelated extensions. The fresh or already upgraded application database uses postgres/migrations/003-enable-search-extensions.sql. Existing script install-extensions.ps1 remains the general extension reconciliation entry point for the original local Compose environment; use the search-specific migration afterwards. Execute through the actual scoped application database container, e.g. PowerShell:
   
   ```powershell
   Get-Content -Raw postgres/migrations/003-enable-search-extensions.sql |
     docker exec -i <application-container> sh -c 'psql -X -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
   ```

   Substitute the actual application container and use the approved operator identity; never pass secrets on the command line. For the upgrade, substitute the 004 file before 003. The files are transactional and fail closed when reviewed extension versions are absent. Existing general migration and bootstrap still preserve graph/queue/cron behaviour.
4. Run postgres/verify-search.sql through the same operator connection and scripts/verify-node-icu.mjs with the actual host Node executable (including the deployed image). The Node check is representative, not exhaustive; official full-ICU binaries are the baseline, not small-ICU or a partial system-ICU build. Record versions, locale coverage and actual runtime evidence. Do not treat a successful TCP healthcheck as search readiness.
5. Apply the owner-specific grant and scope acceptance below before activation. Restore and compare representative source/index/query results; keep the original backups and image. On failure quiesce and restore the pre-upgrade cluster with its compatible image, reconcile subsequent writes from the authoritative owner and reverify. Do not assume extension downgrades work.

For every additional application database, apply the operator migration explicitly. Do not create search extensions in template1, the Temporal databases or postgres maintenance database. Existing database and owner schema names are retained.

## Security and workload isolation

- Keep operator bootstrap and migration credentials out of applications; scoped runtime roles have no superuser, ownership of protected tables, BYPASSRLS or arbitrary DDL. Review PUBLIC schema CREATE, extension function privileges and search_path; use qualified names or trusted explicit search paths. Do not add public to a search path without verifying it cannot be written by untrusted identities. Do not grant blanket business-table access.
- Owner authorises tenant, group, item and field visibility before retrieval, including ranking, snippets, counts, facets, suggestions and caches. Set transaction-local trusted scope on pooled connections and reset on release. RLS is defence in depth, not a complete search authorisation mechanism.
- Upstream BM25 1.5.1 uses index-wide corpus statistics, including rows hidden by RLS. Use physically separate permitted corpora/indexes (or stronger dedicated databases) where confidential scopes differ; never expose a shared hidden corpus's scores or rank signals. Existing RLS candidate fixtures prove returned-row filtering only. Do not enable a shared protected BM25 index on the basis of those tests. No global change to the existing allow_rls setting is made, to preserve existing configurations. Where scopes cannot be isolated, use exact permitted-set native retrieval and ranking without hidden corpus statistics.
- pgvector approximate indexes can filter after candidate selection; iterative scans improve recall but do not establish permission-safe top-N or eliminate timing inference. Exact distance on a materialised authorised set is the baseline for protected retrieval. Use ANN only with validated scope-specific index design, recall and inference evidence. Hybrid combines only independently authorised candidates. Domain source owner and IAM remain authoritative; no global index owned by infrastructure.
- Separate pools and bounded concurrency for indexing, interactive search and ordinary transactions; set per-role or transaction statement_timeout, lock_timeout, idle_in_transaction_session_timeout, work_mem, temp_file_limit, connection limits and appropriate maintenance_work_mem using measured deployment-specific budgets. Never raise global resources merely for search. Bound query length, result count, candidate budget, embedding size, indexing batches, retries and queue depth at the consuming owner. Monitor CPU, memory, WAL, disk, autovacuum, replication/backup lag, compaction and pool latency; shed/defer search work before interfering with business transactions. Keep BM25 inline/manual maintenance bounded and schedule owner-authorised reindexing off-peak; do not grant applications pg_cron administration. Review index growth and extension configuration against the pinned upstream README.
- Treat projections, query text, vectors, index files and backups according to the source classification, region, erasure and retention policy. Protect backups and network credentials; no cross-installation index or shared embedding cache.

## Backup and upgrade

Use existing pgBackRest application repository, WAL/PITR and recovery tooling; no separate vector store. Rehearse physical restore with the exact compatible image and extension libraries, and logical restore/rebuild with reviewed extension versions. Validate graph, queue, cron, relational and search behaviour; do not copy production documents to development. Record RPO/RTO and capacity; derived indexes may be rebuilt from permitted source state, including revocation/tombstones. Restore source visibility before activating derived search. After PostgreSQL/ICU upgrades compare recorded and actual collation versions, identify and rebuild affected objects before refreshing collation metadata; re-evaluate locale, dictionary and relevance evidence. Review upstream BM25 release-specific WAL, compaction and restore notes. Do not change the original default locale in-place.

## Embedding candidates (assessment only)

| Candidate | Model licence | Dimensions / context | Decision |
|---|---|---|---|
| [multilingual-e5-base](https://huggingface.co/intfloat/multilingual-e5-base) | MIT | 768 / 512 tokens; about 100 languages | First CPU baseline; query/passage prefixes and normalisation |
| [BGE-M3](https://huggingface.co/BAAI/bge-m3) | MIT | 1024 / 8192; over 100 languages | Compare long-document and multilingual dense retrieval |
| [Qwen3-Embedding-0.6B](https://huggingface.co/Qwen/Qwen3-Embedding-0.6B) | Apache-2.0 | up to 1024 / 32K; over 100 languages | Compare relevance and resource costs; larger execution budget |

[Transformers.js](https://github.com/huggingface/transformers.js) (Apache-2.0) with [ONNX Runtime](https://github.com/microsoft/onnxruntime) (MIT) CPU is the initial self-hosted execution candidate. Python sentence-transformers or a dedicated local inference worker is conditional on measured compatibility/throughput. The model card licence alone is not approval: review weight/tokeniser/export revision, training and provenance disclosures, model and execution dependencies including native binary notices, security, exact hashes and redistribution terms. Prefer verified safetensors/ONNX, no remote code execution or runtime downloads; no protected text to external providers without separate approval. Model and runtime candidates are not provisioned here. The owning search consumer owns model identity, preprocessing, vector lifecycle, dimension compatibility, model changes/reindex, access and deletion. Use isolated bounded inference compute; no compulsory accelerator or model service.

## Acceptance (not run)

| Gate | Required evidence |
|---|---|
| Build and identity | PostgreSQL 18 ICU build, actual base digest/extension commits, apt closure, licence/notice inventory and vulnerability review; candidate and backup derivative identity |
| Runtime | fresh and existing database paths; required versions, native FTS/stemming, accent, trigram, ICU and vector probe; BM25 ranking/index scan and exact/ANN fixtures; actual Node full ICU |
| Security | real restricted logins, missing/revoked scopes, corpus isolation and inference checks across ranking/counts/facets/cache; permission before top-N, no privilege escalation |
| Capacity | mixed OLTP, search, index build/compaction and embedding pressure; measured latency, bounded resource use and recovery |
| Lifecycle | restart, upgrade from 0.8.2, logical restore and physical PITR with actual indexes, collation drift/reindex, withdrawal/rebuild, rollback and unaffected AGE/PGMQ/cron/Temporal/object storage |
| Integration | independent consumer against public contract; equivalent Desktop, Debian/Coolify and production candidate evidence, not inferred from a development pass |

Existing PostgreSQL Phase 2 fixtures and backup suites remain valid as historical evidence for their own revisions. Execute only after explicit authorisation. No build, test, workflow, deployment or restore was run as part of this change.

#!/bin/sh
# Sourced by the PostgreSQL entrypoint only when initialising a new database.
H1_MIGRATION="$(cat /run/secrets/temporal_migration)"
H1_EXECUTION="$(cat /run/secrets/temporal_execution)"
H1_VISIBILITY="$(cat /run/secrets/temporal_visibility)"
test -n "$H1_MIGRATION" && test -n "$H1_EXECUTION" && test -n "$H1_VISIBILITY"
export H1_MIGRATION H1_EXECUTION H1_VISIBILITY
psql -X -v ON_ERROR_STOP=1 -U temporal_bootstrap -d postgres -f /run/config/temporal-provision.sql
unset H1_MIGRATION H1_EXECUTION H1_VISIBILITY

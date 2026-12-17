#!/usr/bin/env bash
# Applies the migrations to a throwaway Postgres database and runs the
# schema/RLS tests. Usage: PGHOST=... PGUSER=... ./supabase/tests/run_local.sh
set -euo pipefail
cd "$(dirname "$0")/.."
DB="${TEST_DB:-squared_test}"
psql -v ON_ERROR_STOP=1 -q -d postgres -c "drop database if exists $DB" -c "create database $DB"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f tests/local_supabase_stubs.sql
for f in migrations/*.sql; do
  echo "Applying $f"
  psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$f"
done
psql -v ON_ERROR_STOP=1 -q -t -A -o /dev/null -d "$DB" -f tests/rls_test.sql
echo "All database tests passed."

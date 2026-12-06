#!/bin/bash
# Recreate the local test database and apply shim + all migrations.
set -e
D="$(cd "$(dirname "$0")/.." && pwd)"
P="psql -h /tmp -p 5544 -U postgres -v ON_ERROR_STOP=1 -q"
$P -d postgres -c "drop database if exists njoomi" -c "create database njoomi"
$P -d njoomi -f "$D/supabase/tests/00_supabase_shim.sql"
for f in "$D"/supabase/migrations/*.sql; do $P -d njoomi -f "$f"; done
echo "migrations applied"

#!/bin/sh
set -u

PRISMA="./node_modules/.bin/prisma"
LOG=/tmp/migrate.log
STATUS_FILE=/tmp/migrate-status.$$
MAX_ATTEMPTS="${MIGRATE_MAX_ATTEMPTS:-5}"

run_migrations() {
  rm -f "$STATUS_FILE"

  (
    $PRISMA migrate deploy
    status=$?
    printf '%s\n' "$status" > "$STATUS_FILE"
    exit "$status"
  ) 2>&1 | tee "$LOG"

  if [ ! -f "$STATUS_FILE" ]; then
    echo "Migration command exited without reporting a status."
    return 1
  fi

  status=$(cat "$STATUS_FILE")
  rm -f "$STATUS_FILE"
  return "$status"
}

if [ -n "${BASELINE_BEFORE:-}" ]; then
  for d in prisma/migrations/*/; do
    n=$(basename "$d")
    if expr "$n" \< "$BASELINE_BEFORE" > /dev/null; then
      $PRISMA migrate resolve --applied "$n" > /dev/null 2>&1 || true
    fi
  done
fi

attempt=1
last_failed=""
while [ "$attempt" -le "$MAX_ATTEMPTS" ]; do
  echo ">> Running database migrations (attempt $attempt/$MAX_ATTEMPTS)"
  if run_migrations; then
    echo ">> Database migrations complete; starting the application."
    exec "$@"
  fi

  failed=$(sed -n 's/.*The `\([^`]*\)` migration started.*/\1/p' "$LOG" | head -1)
  if [ -z "$failed" ]; then
    failed=$(sed -n 's/^Migration name: \(.*\)$/\1/p' "$LOG" | head -1)
  fi

  if [ -z "$failed" ]; then
    echo "Migration failed for a reason that can't be auto-resolved. Exiting."
    exit 1
  fi

  if [ "$failed" = "$last_failed" ]; then
    echo "Migration $failed failed again after retry. Fix it manually. Exiting."
    exit 1
  fi
  last_failed="$failed"

  echo ">> Clearing failed migration: $failed"
  $PRISMA migrate resolve --rolled-back "$failed" || true

  if [ "${MARK_FAILED_APPLIED:-false}" = "true" ]; then
    echo ">> Marking $failed as applied"
    $PRISMA migrate resolve --applied "$failed" || true
  fi

  attempt=$((attempt + 1))
done

echo "Gave up after $MAX_ATTEMPTS attempts."
exit 1

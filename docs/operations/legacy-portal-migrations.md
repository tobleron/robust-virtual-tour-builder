# Legacy Portal Migrations

Seven of the thirteen migrations in `backend/migrations` belong to the customer portal that was removed in December 2026:

- `20260312000000_portal_customer_access.sql`
- `20260313000001_portal_access_links_and_library.sql`
- `20260313000002_portal_access_link_value.sql`
- `20260313000003_portal_access_link_short_code.sql`
- `20260314000000_portal_recipient_type.sql`
- `20260318000000_portal_assignment_link_controls.sql`
- `20260318000001_portal_assignment_updated_at.sql`

The portal code is gone; these files are not.

## Why they are still here

sqlx records every migration it applies in the `_sqlx_migrations` table and refuses to start when a recorded version is missing from the migrations directory. Deleting the files would break every existing install on its next start, with an error that points at a missing migration rather than at anything the operator did. They are kept so that an install created before December 2026 still starts and still upgrades.

The tables they create are inert: nothing in the builder reads or writes them.

## What retiring them would take

1. A **baseline migration** for new installs: one file that creates the current schema, so a fresh database never needs the portal history.
2. An **upgrade path** for existing installs: keep applying the old files up to the baseline, or mark them as applied, and test it on a database created before the portal removal.
3. A **test** that starts the server against (a) a fresh database and (b) a copy of a pre-removal database, and asserts both reach the same schema.

Until all three exist, deleting the files is a way to break existing installs quietly, which is why this note exists rather than a deletion.

## Condition for retiring

When no supported install predates the portal removal, or when the baseline above ships with a tested upgrade path. [SECURITY.md](../../SECURITY.md) says security fixes go to the latest release only, so the practical question is how long an old install is expected to upgrade across this change.

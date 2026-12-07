# Operations Documentation

Deployment guides, monitoring procedures, and operational runbooks for production deployments.

---

## Documents

### [Deployment Guide](./deployment.md)
Complete guide for deploying via Cloudflare Tunnel to expose the application at `robust-vtb.com`.

**Key Topics:**
- Cloudflare Tunnel setup
- Runtime environment configuration
- Cutover procedures
- Troubleshooting
- Security considerations
- What Tunnel does NOT solve

### [Backup, Restore and Upgrade](./backup-restore.md)
What holds state, consistent backups of the SQLite database while the server
runs, restore procedure, and what an upgrade does to your data.

**Key Topics:**
- WAL-safe backup with `sqlite3 .backup` / `VACUUM INTO`
- Restore and rollback
- Forward-only migrations at startup
- Volumes and healthcheck in the container image

---

### [Legacy Portal Migrations](./legacy-portal-migrations.md)
Why seven migrations for the removed portal are still in the tree, and what a safe retirement would take.

### [Readiness Report](./readiness-report.md)
What a week of hardening put in place, what it did not, the known risks, and the decisions that belong to the owner.

---

## Planned Documents

### [Running the Container](./container-deployment.md)
The operator path for the published image: what has to be set, what holds state,
how to upgrade and roll back, health endpoints, logs, and first-line troubleshooting.

### [Monitoring and Incident Response](./monitoring.md)
The signals the application exposes (`/health`, `/api/health`, `/metrics`, Sentry,
the log files), what to alert on, and what to check first for each common failure.
Says plainly what is still missing: no uptime monitor, no alert routing, no dashboards.

---

## Related Documentation

- **[Architecture Documentation](../architecture/)** - Async processing platform for scaling
- **[Security Documentation](../security/)** - Authentication and rate limiting
- **[Project Runbook](../project/runbook_and_audits.md)** - Performance budgets and audits

---

**Last Updated:** March 19, 2026

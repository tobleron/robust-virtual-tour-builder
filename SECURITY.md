# Security Policy

## Supported versions

Security fixes go to the latest release on the `main` branch. Older versions are not patched.

## Reporting a vulnerability

Please do not open a public issue for a security problem.

Report it privately through GitHub: open the **Security** tab of this repository and choose **Report a vulnerability** (private vulnerability reporting).

Include what you found, the steps to reproduce it, and the version or commit you tested. You will get an acknowledgement, and a fix or an explanation once the report is reviewed. Please allow reasonable time for a fix before disclosing publicly.

## Scope

In scope: the builder frontend, the Rust backend (authentication, sessions, uploads, project import/export), and the Docker image.

Out of scope: denial of service by sending very large traffic volumes, and issues that need physical access to the server.

## Notes for operators

- Set a strong `JWT_SECRET` and keep it out of version control.
- Run the backend behind HTTPS when it is reachable from the internet.
- See `docs/security/` for authentication and rate-limit details.

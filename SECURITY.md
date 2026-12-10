# Security

The supported line is 0.1.x. Report security problems privately through the repository's [security advisory form](https://github.com/faveroo/mboxstreak/security/advisories/new). Include the affected revision, required access, impact and a minimal sanitized reproduction. Do not include customer data, Erlang cookies or credentials.

The release is intended for embedding in a trusted application on one BEAM node. The trust boundaries, residual risks and mitigations are documented in [the threat model](docs/design.md). Known operational limitations and the measured test scope are recorded in [validation](docs/validation.md). A clean dependency audit reflects the advisories published at the time it ran.

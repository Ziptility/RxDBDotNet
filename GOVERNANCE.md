# Project Governance

**RxDBDotNet** is an open-source project licensed under the [MIT License](LICENSE) and maintained under the [Ziptility](https://github.com/Ziptility) GitHub organization.

## Roles & Responsibilities

### Contributors

Anyone who participates in the repository—by reporting issues, proposing designs, improving documentation, submitting pull requests, or helping others—is a contributor. Contributors agree to uphold the [Code of Conduct](CODE_OF_CONDUCT.md) and follow [CONTRIBUTING.md](CONTRIBUTING.md).

### Maintainers

Maintainers are stewards appointed by the Ziptility engineering team (and trusted community contributors invited over time based on sustained, high-quality contributions). Maintainers are responsible for:

- Reviewing and merging pull requests into `main`.
- Maintaining backward compatibility, security invariants, and formal protocol verification (`formal/replication-protocol/`).
- Triaging GitHub issues and coordinating private security disclosures under [SECURITY.md](SECURITY.md).
- Cutting Semantic Versioning releases and publishing packages to NuGet.org.
- Enforcing the [Code of Conduct](CODE_OF_CONDUCT.md).

## Decision-Making Process

- **Routine changes** (bug fixes, documentation improvements, test additions, non-breaking enhancements): Decided via pull request review and lazy consensus among maintainers.
- **Breaking changes & protocol/schema changes** (public API changes, GraphQL schema changes, checkpoint or authorization semantic changes, target framework or Hot Chocolate major upgrades): Require an open GitHub issue explaining the motivation, security and migration impact, and explicit maintainer sign-off before merging. Changes affecting protocol semantics must update the TLA+ model and pass `./scripts/check_tla.sh`.
- **Conflict resolution**: Maintainers seek technical consensus through written rationale on GitHub issues and pull requests. When consensus cannot be reached, the project maintainers holding merge authority make the final decision and record the reasoning publicly on the issue or pull request.

## Merge & Quality Gates

All changes land on `main` via squash-merged pull requests with:

- Signed commits (`git commit -S`) and Conventional Commits PR titles.
- Passing CI checks (NuGet lockfile bijection, tracked-secret scan, triage/review-gate workflow tests, locked restore, zero-warning Release build, NuGet pack, unit/property/integration tests, example client build).
- Passing CodeQL security scanning and TLA+/TLC formal verification (`./scripts/check_tla.sh`).
- Passing `external-pr-approval` check: `.github/CODEOWNERS` (`* @richardzip`), issue templates, `.github/dependabot.yml`, and `.github/workflows/triage-and-review-gate.yml` (bridged from `pull_request` and `pull_request_review` events by `.github/workflows/pr-review-signal.yml` without `pull_request_target`) assign `@richardzip` to opened issues and pull requests, request review on open non-maintainer pull requests, and publish the `external-pr-approval` check run—passing automatically for same-repository pull requests authored by `@richardzip` and requiring the latest decisive review (`APPROVED`, `CHANGES_REQUESTED`, or `DISMISSED`) from `@richardzip` to be `APPROVED` on the current `HEAD` commit for all other pull requests (external forks, bots, and other contributors).
- Resolved review threads.

## Release Governance

- Releases strictly follow [Semantic Versioning 2.0.0](https://semver.org/).
- Only maintainers may create and push signed annotated release tags (`vX.Y.Z`) after `<Version>` in both `src/RxDBDotNet/RxDBDotNet.csproj` and `src/RxDBDotNet.SqlServer/RxDBDotNet.SqlServer.csproj` along with `CHANGELOG.md` are updated via pull request and all checks on `main` are green.
- Releases are published exclusively through `.github/workflows/release.yml` with deterministic packing, SHA-256 checksums, and SLSA build provenance attestation—never from unverified local builds.

## Governance Changes

Substantive changes to this document require a pull request with maintainer review and approval.

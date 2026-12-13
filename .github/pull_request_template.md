## Summary

<!-- Briefly describe what this pull request changes and why. -->

Closes #

## Type of Change

- [ ] Bug fix (`fix:`)
- [ ] New feature (`feat:`)
- [ ] Breaking change (`feat!:` / `fix!:`)
- [ ] Documentation (`docs:`)
- [ ] Build, CI, or tooling (`build:` / `ci:` / `chore:`)

## Verification Checklist

- [ ] Commits are signed (`git commit -S`) and PR title follows [Conventional Commits](https://www.conventionalcommits.org/).
- [ ] Repository hygiene and workflow guards pass (see step 1 in [CONTRIBUTING.md](https://github.com/Ziptility/RxDBDotNet/blob/main/CONTRIBUTING.md#local-verification)).
- [ ] Solution restores in locked mode and builds cleanly with zero warnings (`dotnet restore --locked-mode && dotnet build --configuration Release --no-restore`).
- [ ] Full public-API-only test suite passes with `100.00%` line and branch coverage across both `RxDBDotNet` and `RxDBDotNet.SqlServer` (`python3 -B scripts/check_coverage.py`, with zero `InternalsVisibleTo` or `[ExcludeFromCodeCoverage]` in `src/` or root MSBuild `*.props`/`*.targets`).
- [ ] TLA+/TLC formal verification passes (`./scripts/check_tla.sh`), and `formal/replication-protocol/` was updated if protocol, checkpoint, or authorization behavior changed.
- [ ] Documentation (`README.md`, `docs/`, `CHANGELOG.md`, `AGENTS.md`) was updated where applicable.
- [ ] Verified no secrets, credentials, or machine-local paths are included in the diff.

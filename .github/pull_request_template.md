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
- [ ] Repository hygiene guards pass (`python3 -B scripts/check-nuget-lockfiles.py`, `python3 -B scripts/check-tracked-secrets.py`, and `python3 -B -m unittest scripts/test_check_coverage.py`).
- [ ] Solution restores in locked mode and builds cleanly with zero warnings (`dotnet restore --locked-mode && dotnet build --configuration Release --no-restore`).
- [ ] Full public-API-only test suite passes with `100.00%` line and branch coverage across both `RxDBDotNet` and `RxDBDotNet.SqlServer` (`python3 -B scripts/check_coverage.py`, with zero `InternalsVisibleTo` or `[ExcludeFromCodeCoverage]` in `src/` or root MSBuild `*.props`/`*.targets`).
- [ ] TLA+/TLC formal verification passes (`./scripts/check_tla.sh`), and `formal/replication-protocol/` was updated if protocol, checkpoint, or authorization behavior changed.
- [ ] Documentation (`README.md`, `docs/`, `CHANGELOG.md`, `AGENTS.md`) was updated where applicable.
- [ ] Verified no secrets, credentials, or machine-local paths are included in the diff.

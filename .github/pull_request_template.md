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
- [ ] Repository hygiene guards pass (`python3 -B scripts/check-nuget-lockfiles.py` and `python3 -B scripts/check-tracked-secrets.py`).
- [ ] Solution restores in locked mode and builds cleanly with zero warnings (`dotnet restore --locked-mode && dotnet build --configuration Release --no-restore`).
- [ ] Relevant unit, `CsCheck` property, and Docker SQL Server/Redis integration tests pass (`dotnet test`).
- [ ] TLA+/TLC formal verification passes (`./scripts/check_tla.sh`), and `formal/replication-protocol/` was updated if protocol, checkpoint, or authorization behavior changed.
- [ ] Documentation (`README.md`, `docs/`, `CHANGELOG.md`, `AGENTS.md`) was updated where applicable.
- [ ] Verified no secrets, credentials, or machine-local paths are included in the diff.

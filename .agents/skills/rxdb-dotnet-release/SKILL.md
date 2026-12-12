---
name: rxdb-dotnet-release
description: SemVer release checklist for Ziptility/RxDBDotNet covering version bump, CHANGELOG.md, CI/CodeQL/TLC verification, signed annotated vX.Y.Z tagging for release.yml, and post-publish NuGet.org and GitHub Release checks.
---

# RxDBDotNet Release Runbook

Use this checklist to prepare and publish a Semantic Versioning release of `RxDBDotNet` and `RxDBDotNet.SqlServer` to NuGet.org and GitHub Releases. Never push a release tag or trigger `.github/workflows/release.yml` without explicit maintainer approval.

## 1. Determine the Next Semantic Version

Follow [Semantic Versioning 2.0.0](https://semver.org/):

- **MAJOR (`X.0.0`)**: Breaking public API, GraphQL schema, authorization, or protocol changes.
- **MINOR (`X.Y.0`)**: Backward-compatible features or options.
- **PATCH (`X.Y.Z`)**: Backward-compatible bug or security fixes.
- **Prerelease (`X.Y.Z-rc.1`)**: Optional pre-release tag (`release.yml` automatically marks tags containing `-` as GitHub prereleases).

## 2. Prepare the Release PR on `main`

Create a signed pull request updating:

1. `src/RxDBDotNet/RxDBDotNet.csproj` and `src/RxDBDotNet.SqlServer/RxDBDotNet.SqlServer.csproj`: set `<Version>X.Y.Z</Version>` identically in both projects.
2. `CHANGELOG.md`: promote `[Unreleased]` items into a dated `## [X.Y.Z] - YYYY-MM-DD` heading (required by `.github/workflows/release.yml`'s `Verify tag matches csproj Version and CHANGELOG.md` step) and update the bottom comparison links.
3. Update any version-specific notes in `README.md`, `src/RxDBDotNet.SqlServer/README.md`, or `docs/` if applicable.

Run full local verification before merging (see `.agents/skills/rxdb-dotnet-verification/SKILL.md`):

- Lockfile and tracked-secret guards (`scripts/check-nuget-lockfiles.py`, `scripts/check-tracked-secrets.py`)
- `dotnet restore --locked-mode` and `dotnet build --configuration Release --no-restore`
- `dotnet pack src/RxDBDotNet/RxDBDotNet.csproj --configuration Release --no-build --no-restore` and `dotnet pack src/RxDBDotNet.SqlServer/RxDBDotNet.SqlServer.csproj --configuration Release --no-build --no-restore` (inspect both generated `.nupkg` versions and embedded `README.md` files)
- Full `dotnet test` suite (including `CsCheck` property tests and Docker SQL Server + Redis integration tests)
- `./scripts/check_tla.sh`

Wait until all required GitHub checks (`CI`, `CodeQL`, and TLC verification) are green on `main` after the release PR merges.

## 3. Create and Push the Signed Annotated Release Tag

From a clean, up-to-date `main` checkout:

```bash
git checkout main
git pull --ff-only origin main
git tag -s "vX.Y.Z" -m "Release vX.Y.Z"
git tag -v "vX.Y.Z"
git push origin "vX.Y.Z"
```

Pushing `vX.Y.Z` automatically triggers `.github/workflows/release.yml`, which:

1. Validates the SemVer tag format (`vMAJOR.MINOR.PATCH[-prerelease]`).
2. Re-runs `.github/workflows/ci.yml` against `refs/tags/vX.Y.Z`.
3. Verifies `<Version>` in both `src/RxDBDotNet/RxDBDotNet.csproj` and `src/RxDBDotNet.SqlServer/RxDBDotNet.SqlServer.csproj` and the `## [X.Y.Z]` section in `CHANGELOG.md` match the tag.
4. Packs deterministic `RxDBDotNet.X.Y.Z.{nupkg,snupkg}`, `RxDBDotNet.SqlServer.X.Y.Z.{nupkg,snupkg}`, and `SHA256SUMS.txt`.
5. Attests SLSA build provenance (`actions/attest-build-provenance`).
6. Authenticates via NuGet OIDC Trusted Publishing (`vars.NUGET_USER`) or `secrets.NUGET_API_KEY` and pushes both `RxDBDotNet` and `RxDBDotNet.SqlServer` (with symbols) to `https://api.nuget.org/v3/index.json` (`--skip-duplicate`).
7. Creates or updates the GitHub Release with both packages' `.nupkg`, `.snupkg`, and `SHA256SUMS.txt`.

If a transient failure interrupts publishing after the tag already exists, re-run via `workflow_dispatch` on `.github/workflows/release.yml` with `tag: vX.Y.Z` rather than force-pushing or re-tagging.

## 4. Post-Publish Verification

1. Confirm `.github/workflows/release.yml` succeeded for `vX.Y.Z`.
2. Confirm the GitHub Release page lists `vX.Y.Z`, release notes, both `.nupkg`/`.snupkg` pairs, and `SHA256SUMS.txt`.
3. Confirm both `https://www.nuget.org/packages/RxDBDotNet/X.Y.Z` and `https://www.nuget.org/packages/RxDBDotNet.SqlServer/X.Y.Z` are indexed, render their embedded `README.md` cleanly, and carry the expected target framework (`net8.0`) and dependencies.

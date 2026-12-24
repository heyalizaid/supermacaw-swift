# Releasing SuperMacaw for iOS

[Swift Package Manager](https://docs.swift.org/main/documentation/packagemanagerdocs/releasingpublishingapackage/) distributes this library from its public Git repository. **Pushing the version tag publishes the package.** Approve the commit before tagging. The optional GitHub Release job publishes the notes separately.

## Test the candidate

Run `swift test` and verify the iOS simulator and example checks on a macOS runner. Review `Package.swift`, the privacy manifest, examples and the SuperMacaw SDK License. Test Universal Links and permission changes on a signed device before rolling out to customers. Preserve the package name and product `SuperMacaw`.

## Protect the release path

Restrict changes to `main`, release tags and `.github/workflows` to trusted maintainers. Use a tag ruleset that limits creation and blocks updates and deletion. Require a reviewed change for the release commit. [Create a GitHub environment](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments) called `release` with required reviewers and release tags only. Disable bypass and self-review when a second reviewer is available.

CI runs with read-only repository access. The preflight checks package metadata, the license, changelog order and common credential patterns. Tag builds must point to a commit on `main`. Review the files yourself as well. Automated checks cannot identify every kind of private data.

## Approve a GitHub release

1. Pick a new numeric `major.minor.patch` version. Increment the patch for fixes, the minor for compatible additions and the major for incompatible API changes. During the 0.x beta, call out breaking changes and migration steps explicitly.
2. Add a new `## X.Y.Z` section at the top of `CHANGELOG.md` with at least one bullet. Update the version in the README and the agent instructions. Run `python3 .github/check_release.py --tag X.Y.Z` with the intended version.
3. Review the passing CI run on the exact release commit. To create a GitHub Release, set the repository Actions variable `RELEASE_APPROVED_TAG` to the approved version before pushing its tag. Leave it unset for Git-only distribution.
4. Push a single new numeric tag, for example `0.1.1`, with no prefix. Never move an existing tag. A GitHub Release, if requested, requires the protected environment approval. Review the tag and commit before approving it.
5. Verify the release page and a fresh consumer installation. Clear the approval variable. Rerunning a completed GitHub release leaves existing release notes untouched. Manual workflow dispatch runs checks only.

For the consumer check, add the repository URL and exact version in a clean Xcode project. Resolve packages, inspect `Package.resolved` for the intended commit and build with `import SuperMacaw`. Keep signing certificates, provisioning profiles and server credentials out of this repository.

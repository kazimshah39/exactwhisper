# Syllaroute community speech plugins

Submit source to the **main Syllaroute repository**, not a binary or a separate marketplace repo. This directory contains source-review metadata, not the public feed. Source-only entries are never installable in Discover. The fixed-reply developer example can be packaged for local QA only; it is excluded from public feed generation.

## Contributor quickstart

1. Start with [the native fixed reply sample](examples/fixed-reply/) and the [v1 executable protocol](../Examples/README.md). Use a stable UUID from `uuidgen` (lowercase). Build an Apple Silicon standalone executable that reads one JSON request and returns one JSON response. Keep all code and dependencies reviewable. Do not write or retain dictation audio or add background services. Use an officially supported provider API if needed; document credentials separately and never put secrets in metadata.
2. Test [manual installation](../Examples/README.md#install-the-fixed-reply-sample) with a manifest and its local executable. Pick the engine in a QA workflow and check a short take. If it needs a remote connection, declare the exact audio destination and use the workflow approval; only the user can give it.
3. Open a PR with the source, `LICENSE`, a `README.md` with build steps and provider requirements, and one `PluginRegistry/community-v1/<uuid>.json`. [Copy the sample entry](community-v1/4a4f28f0-680c-4248-9238-a8a9aaad941d.json). Set `sourceDirectory` to your checked-in directory; only source review fields are accepted, never release URLs, checksums or binaries. Run `python3 scripts/plugin_catalog.py validate`. PR CI checks metadata against the base branch validator without running contributor code or accessing signing secrets.

Reviewers check source and dependencies, licensing, exact audio destination and retention, authorized provider access, credentials, and a reproducible build. Review consent, failure handling and the protocol limits. A merged PR is not a release.

## Maintainer release (not performed by CI)

1. Build the standalone executable from the reviewed commit on a separate build environment without release secrets. Check its source/dependencies and `otool -L` output; bundle no third-party loaders, scripts or dylibs. Save the reviewed commit SHA for the release notes. Sign only that build on the trusted release Mac. Pass the approved Developer ID Application identity and a Keychain notarization profile, not credentials in command-line flags:

   ```sh
   python3 scripts/plugin_catalog.py package \
     PluginRegistry/community-v1/<uuid>.json /absolute/path/to/reviewed-binary 1.0.0 \
     --identity '<Developer ID Application identity>' --notary-profile '<keychain profile>' \
     --out build/plugin-release
   ```

   For later releases pass `--previous-feed /path/to/current/catalog-v1.json` to preserve the other entries and require a new version for this plugin. The tool checks the architecture and team, signs with hardened runtime, waits for successful notarization, and writes the exact asset, receipt and size/hash metadata. Apple cannot staple a ticket to a standalone binary; keep the notarization receipt and use online Gatekeeper assessment before releasing. `--qa` skips notarization and writes a separately named local fixture; never publish its output. The command never uploads to GitHub.
2. On the **same project repository**, draft a release tagged `plugin-<uuid>-v<version>` at the reviewed commit. Upload the exact signed asset as `<uuid>-<version>-arm64` before publishing. Enable immutable releases if available; publish a new version rather than replacing bytes. After the release is accessible, publish the generated `catalog-v1.json` at the project's fixed HTTPS URL (without redirects). Downloads derive their URLs from the configured GitHub owner/repo and the versioned identity, not a contributor-supplied URL. The app validates size, SHA-256, and the expected Developer ID team and binary identifier before installing.
3. For a public build, supply `SYLLAROUTE_PLUGIN_REPOSITORY=owner/repo` and `SYLLAROUTE_PLUGIN_CATALOG_URL=https://…/catalog-v1.json` as Xcode build settings. These are baked into the signed app; there is no user-editable feed. First verify a real published release in signed QA on a separate profile. Do not list items before their assets are accessible. If a release must be withdrawn, remove it from the feed; it is not silently uninstalled on a user's Mac.

## Official plugins

[Parakeet](plugins/parakeet/), [Cohere Transcribe (Local)](plugins/cohere-local/) and [OpenAI Compatible](plugins/openai-compatible/) are released by the same maintainer process. The signed host reserves their IDs; authors cannot claim Official status by editing metadata. The local plugins use reviewed model-data lists included in the signed app. Installing a plugin does not fetch a model. Changing the pinned files needs a new host build. Do not ship helper executables, downloaded runtimes, archives or extra libraries.

OpenAI Compatible’s `destination: null` is a registry placeholder: Discover displays **Configurable server**, not **On-device**. The host records the actual transcription endpoint and workflow approval at setup. The private request extension is limited to this catalog-installed executable; it does not change what manually installed or community plugins receive.

## Local milestone vs. public launch

The local app has no public feed URL or remote configured today. It shows an unconfigured catalog and retains manual import. Public launch needs an approved GitHub owner/repo and project HTTPS host, the first reviewed commit and notarized immutable release, and a new configured build. No public uploads, repo creation, or package publishing are part of local QA. See [Apple’s notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) and [GitHub’s release guidance](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository).

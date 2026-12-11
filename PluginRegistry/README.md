# ExactWhisper community speech plugins

Submit source to the **main ExactWhisper repository**, not a binary or a separate marketplace repo. The `community-v1/` directory contains source-review metadata, not installable listings. Source-only entries are never installable in Discover. The fixed-reply developer example can be packaged for local QA only; it is excluded from public feed generation.

## Contributor quickstart

1. Start with [the native fixed reply sample](examples/fixed-reply/) and the [v1 executable protocol](../Examples/README.md). Use a stable UUID from `uuidgen` (lowercase). Build an Apple Silicon standalone executable that reads one JSON request and returns one JSON response. Keep all code and dependencies reviewable. Do not write or retain dictation audio or add background services. For community submissions, use an officially supported provider API if needed; document credentials separately and never put secrets in metadata.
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
2. On the **same project repository**, draft a release tagged `plugin-<uuid>-v<version>` at the reviewed commit. Upload the exact signed asset as `<uuid>-<version>-arm64` before publishing. Do not mark a plugin release as **Latest** (`gh release create --latest=false`). Enable immutable releases if available; publish a new version rather than replacing bytes. After the release is accessible, publish the generated `catalog-v1.json` at the project's fixed HTTPS URL (without redirects). Downloads derive their URLs from the configured GitHub owner/repo and the versioned identity, not a contributor-supplied URL. The app validates size, SHA-256, and the expected Developer ID team and binary identifier before installing.
3. The build settings in [`project.yml`](../project.yml) bake the project repository and fixed HTTPS feed into the signed app; users can't change the feed. Check the feed against the exact staged files, then repeat with the anonymously downloaded files after publishing the assets:

   ```sh
   python3 -I scripts/plugin_catalog.py audit-release PluginRegistry/full-models/catalog-v1.json /path/to/plugin-files
   ```

   This checks reviewed metadata, size, SHA-256, architecture, signing identity, and Apple notarization without installing or running a plugin. Verify the public listing in signed QA on a separate profile before updating the daily build. To withdraw a release, remove its entry from the feed; installed copies are not silently uninstalled.

## Official plugins

[Parakeet](plugins/parakeet/), [Cohere Transcribe (Local)](plugins/cohere-local/) and [OpenAI Compatible](plugins/openai-compatible/) are released by the same maintainer process. Official plugin titles identify the engine family, not a downloaded model. The signed host reserves their IDs and supplies consistent titles; authors cannot claim Official status by editing metadata. The local plugins use reviewed model-data lists included in the signed app, one per model ID. Installing a plugin does not fetch a model. The signed executable must support every model ID in its catalog entry. Changing the pinned files or introducing a new official model ID needs a new host build. Publish a catalog entry with additional model IDs only after the corresponding signed, notarized executable is available. Do not ship helper executables, downloaded runtimes, archives or extra libraries.

OpenAI Compatible’s `destination: null` is a registry placeholder: Discover displays **Configurable server**, not **On-device**. The host records the actual transcription endpoint and workflow approval at setup. The private request extension is limited to this catalog-installed executable; it does not change what manually installed or community plugins receive.

## Experimental plugin

[Codex Dictation](plugins/codex-dictation/) is a maintainer-published experiment in Discover, not an official OpenAI integration. It uses a file-backed Codex sign-in and an unsupported ChatGPT endpoint. It may stop working. Installation does not grant workflow upload permission. This listing does not change the supported-API requirement for community submissions.

## Public catalog

The [production catalog URL](https://raw.githubusercontent.com/kazimshah39/exactwhisper/main/PluginRegistry/full-models/catalog-v1.json) and [plugin release location](https://github.com/kazimshah39/exactwhisper/releases) are configured in `project.yml`. The checked-in feed names signed ExactWhisper packages; publish the listed assets before exposing the feed. The expanded catalog lists seven Cohere models and six Parakeet models. Build 6 and later use `full-models/catalog-v1.json` so they can see the expanded releases. Keep the previous `catalog-v1.json` pinned to the last releases it can read; adding unfamiliar model IDs there would break Discover on build 5. Both feeds use the same schema, release location, and signed installer. No settings migration is needed. When ExactWhisper copies a profile from an earlier build, it moves known older model layouts into the per-model folders in the copy only. The host still verifies those model files before use. Manual import remains independent of the feed. App installers follow the separate [Mac app release guide](../docs/app-release.md). See [Apple’s notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) and [GitHub’s release guidance](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository).

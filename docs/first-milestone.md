# First working milestone

This is a product brief, not approval to implement. Follow the research and approval gate in [AGENTS.md](../AGENTS.md).

## Build order after approval

1. Prove the background lifecycle, two registered shortcuts, and safe insertion with fixed text.
2. Wire one shortcut to Apple on-device speech. Compare Apple modules and multilingual Whisper with the same language set before choosing what ships.
3. Wire the other shortcut to a separately installed fixed-reply executable, then try a documented API example.
4. Add shared personal corrections, the shortcut-aware Say & Test, and term-pack import/export.

## Shortcut and insertion

No menu-bar status icon. Show the Dock icon when Settings opens. Close Settings to hide the running app’s Dock icon without quitting; shortcuts stay active. Finder or Spotlight reopens the same Settings window and restores the Dock icon. Keep Quit as an explicit action. Show a temporary top-center capsule only during dictation or when the user needs to take action. The capsule measures 69 × 36 points while recording, 20 points below the usable display’s top edge. Keep ordinary recording and processing compact; hover reveals Cancel, also available to accessibility tools. Keep pending-paste and Recovery messages readable in expanded feedback. No live transcript preview or extra audio destination.

Start with one local shortcut. Add another without changing the first. Each shortcut has a name, key combination, engine connection, model, language, Raw/Clean format, and dictionary setting. Capture immediately, prepare the selected engine in parallel, and show which engine is active. Ignore competing shortcuts during an active recording and show shortcut conflicts in Settings. Do not submit or paste into a different target when focus changes; present Copy instead.

## Optional fallback per shortcut

Add an **If this engine fails** field to **Add Shortcut**, below the primary engine and model. Default: **Save to Recovery**. Optional: **Try another engine**, then select one different, compatible, configured engine connection and model. The same picker offers ready on-device models and enabled remote APIs or plugins. Before enabling a remote backup, show the destination and explain that it will receive the recording automatically on failure, including if the primary is local or the first API already received the audio. Require explicit permission per shortcut and reconfirm if the destination changes. Keep the normal offline shortcut independent.

Freeze the route, fallback preference, language, formatting and original insertion target at key-down. Run the selected primary route first. On a recognized failure such as a connection error, timeout or service outage, try the saved recording once with the selected backup. Show the engine switch; use the original shortcut’s dictionary and formatting. Do not fall back on cancellation or valid silence. If the backup is unavailable, incompatible, no longer approved, or known to be unreachable, use Recovery; do not gate all attempts on a generic internet check. Never run the two engines in parallel or silently send audio to a remote provider. If both attempts fail, use Recovery. This is still the original live dictation, so auto-paste only if enabled and the original field is still safe. A later manual retry from Recovery never auto-pastes.

Use one backup per shortcut, after an actual failure, not a global list or overlapping attempts. Add it only after both routes and manual Recovery are proven.

## Recover a failed dictation

- An offline shortcut works without internet once its model is ready. If an API transcription fails (no connection, timeout, or provider error), show the route and what happened. If the shortcut has no usable fallback or its fallback also fails, tell the user whether the audio was saved for Recovery. Treat the provider result as authoritative; do not block on a guess about internet access.
- Keep failed audio on this Mac, outside sync, in a small **Recovery** list in Settings. Proposed limit: three recordings for 24 hours, including across app restarts. Show expiry and allow **Discard**. Do not overwrite an earlier recording silently if the list is full. Never save cancelled takes or successful recordings in Recovery; remove recovered audio after success. Clearly report if saving the audio fails.
- Offer **Retry** with the original route, or **Use Offline** if a compatible on-device model is ready. Either action must be explicit. Never upload automatically when the internet returns, run any fallback the user did not choose, or keep guessing until a request succeeds. A recovered transcript is ready to paste; do not insert it into whichever app happens to be open when the retry finishes.

## Auto-paste and Paste Last Dictation

- **Auto-paste** is on by default and configurable per shortcut. When off, leave the result ready to paste from memory without copying it. Also hold the result if the original field changed or could not be verified.
- Register a separate, user-chosen **Paste Last Dictation** shortcut. It inserts the most recent successful result at the current cursor, even if the first paste already worked. It does not record again, call a provider, or send Return. **Copy** is a separate, explicit action. When there's no result, say so rather than using clipboard data.
- Prefer direct insertion without touching the clipboard where supported. For apps that require Cmd+V, stage text only during the paste. Mark that temporary entry as transient and app-generated so [compatible clipboard managers](https://nspasteboard.org/) skip it, then restore the previous clipboard if it is still ours. If the user copies something new, never overwrite it. Keep the last transcript in memory only; the recovery list holds failed audio, not transcript history.

[Apple’s pasteboard change count](https://developer.apple.com/documentation/appkit/nspasteboard/changecount) supports checking whether clipboard contents changed.

## Quiet cancellation

Escape cancels a recording or transcription by default. Turn it off in General, alongside app-wide Paste Last Dictation and permissions. Escape and clicking the indicator both hide it immediately without a message or sound, do not paste or replace the last result, and do not add a Recovery item. An existing Recovery take is kept if its retry is cancelled. Escape passes through when idle, disabled, or editing a shortcut. Audio already sent to an API cannot be recalled.

## Engine choice and readiness

Each shortcut uses its workflow’s primary engine. Workflows lists that assignment, the language and optional backup, and the current dictation. Engines is a compact model catalog: built-in models show language-specific readiness and downloads, and added models show their plugin or connection name without listing workflow assignments. Opening the page does not run plugins, call an API, or start downloads. Apple Speech has two choices: **Standard** (`SpeechTranscriber`) and **Extended Languages** (`DictationTranscriber`). The labels do not change stored model IDs. Show readiness and explicit download actions in the workflow editor before enabling a new or changed local primary. Users may save the workflow disabled. An unready backup is a warning, not a reason to block a ready primary. Do not silently disable existing workflows, change destinations, or download assets merely because a workflow is selected.

### Download and storage controls

Apple Speech is the only built-in engine for new workflows. macOS manages its language files; cancelling asks macOS to stop and releasing a locale does not guarantee deletion. Catalog-installed Parakeet and Cohere Transcribe (Local) use explicit, signed-app-defined model data downloads. Syllaroute verifies the files before showing Ready offline. Cancel discards the unfinished transfer; Remove Download leaves workflow choices intact. Existing Whisper workflows can keep using a valid cached model, and users can explicitly clear its storage. No new Whisper download is offered.

## Engine boundary

The host manages recordings and insertion. A manually installed manifest identifies a trusted separately installed executable. One invocation receives a versioned request containing only the temporary WAV path, optional language, and that connection's settings. It returns a single transcript or error. Bound execution time and output, delete working WAVs when finished unless a failed take is retained under the Recovery policy, and display a remote connection's destination before enabling it. Use the fixed-reply sample to test routing before adding a documented OpenAI-compatible speech example.

### Plugin discovery and submissions

Plugins opens on a searchable Discover catalog with On-device and Network filters, Official and Community labels, and a separate Installed tab for setup, removal and manual manifest import. Existing API connections keep working. When OpenAI Compatible is installed, users can explicitly move a connection without changing its model, Keychain reference, saved audio approvals or workflow choices. The plugin supports multiple named connections with one or more manually entered transcription models each. Only the unchanged, verified first-party connector receives the selected connection’s endpoint and key over private stdin, after workflow approval. Manual and community v1 plugins don’t receive host credentials. The separate process is not a sandbox.

The [public plugin catalog](../PluginRegistry/README.md#public-catalog) uses source-only submissions in the main repo, maintainer-built Apple-notarized releases, and explicit installs from Discover. Syllaroute plugins remain speech-to-text only and use its executable contract. Manual imports remain separate.

## Dictionary boundary

Keep personal entries separate from packs. Use Syllaroute’s own readable JSON for personal dictionary backup and restore and for sharing term packs. FluidVoice’s export is a reference for readability, not a format to import. Validate and preview imported packs as inactive data before enabling them. Share enabled packs by default and allow a shortcut to use a subset. Personal corrections take priority; conflicting pack rules stay unapplied until resolved. Disabling one pack must not remove a personal entry or another active pack's contribution.

Raw leaves the recognizer's formatting alone; dictionary replacements are separately controlled. Clean adjusts spacing and punctuation without rewriting meaning or calling a second service. Apply approved phrase corrections on-device. Pass spelling hints only to capable engines, and never to a remote connection without opt-in. Keep only the last result in memory for **Correct Last Dictation**. Save the proposed correction only after approval and test it via **Say & Test**; defer monitoring pasted fields.

### Built-in packs

Five optional starter packs ship with the app: Web Development, iOS / macOS, DevOps & Cloud, Data & AI, and Design. Built-ins are separate from imported packs, off by default, and selectable per shortcut. Apple’s DictationTranscriber uses selected vocabulary as on-device hints. SpeechTranscriber, Whisper, API, and executable plugin requests do not receive hints. There is no community term-pack catalog or licensed pack.

## Acceptance

- Open Settings and see the Dock icon. Close Settings and verify the running app’s icon disappears while the same process and shortcuts stay active. Reopen via Finder/Spotlight and verify Settings and the icon return without a second process or window. Quit from Settings and verify it exits. No menu-bar status icon at any point. The Dock toggle is planned, not implemented.
- Use two shortcuts in Ghostty and TextEdit without changing settings in between. Confirm correct route, visible status, insertion without Return, and Copy when the focus changes. Cancel a take and confirm its WAV is deleted.
- Disconnect the network during an API take and confirm it can be recovered after restart. Verify explicit same-route retry and offline retry, no background upload or paste after retry, visible expiry, queue-full behavior, and cleanup on success/discard. Prove that a configured API outage can run an explicitly approved remote backup once, and that unapproved routes never receive audio. In Ghostty and TextEdit, test auto-paste off, repeat paste in a new field, rich clipboard restoration, and preserving a new copy made during paste. Only explicit Copy should leave dictation on the clipboard.
- Try English, French, Turkish, and mixed English/Turkish on local engines; record language or model limits rather than masking them with a network fallback.
- Import one sample term pack. Test the same phrase via local speech and the sample executable. Disable the pack and verify a personal correction still works. Confirm an API connection receives no vocabulary without opt-in.

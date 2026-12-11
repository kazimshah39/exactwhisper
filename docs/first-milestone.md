# First working milestone

This is a product brief. Follow the research and planning workflow in [AGENTS.md](../AGENTS.md).

## Build order

1. Prove the background lifecycle, two registered shortcuts, and safe insertion with fixed text.
2. Wire one shortcut to Apple on-device speech. Compare Apple modules and multilingual Whisper with the same language set before choosing what ships.
3. Wire the other shortcut to a separately installed fixed-reply executable, then try a documented API example.
4. Add one personal dictionary for local text replacements and portable import/export.

## Brand and app icon

Charcoal (`#1A1A1A`) is ExactWhisper’s primary brand color. The supplied E-wave app icon uses five warm-white (`#F8F7E9`) strokes on solid charcoal (`#181818`). Its editable artwork is bundled in `ExactWhisper/Resources/AppIcon.icon`.

## Shortcut and insertion

No menu-bar status icon. Show the Dock icon when Settings opens. Close Settings to hide the running app’s Dock icon without quitting; shortcuts stay active. Finder or Spotlight reopens the same Settings window and restores the Dock icon. Keep Quit as an explicit action. Show a temporary top-center capsule only during dictation or when the user needs to take action. While recording, the capsule is 69 × 36 points and sits 20 points below the usable display’s top edge. Keep ordinary recording and processing compact; hover reveals Cancel, also available to accessibility tools. Keep pending-paste and Recovery messages readable in expanded feedback. No live transcript preview or extra audio destination.

Start with one local shortcut. Add another without changing the first. Each shortcut has a name, key combination, engine connection, model, language, Raw/Clean format, and dictionary setting. Capture immediately, prepare the selected engine in parallel, and show which engine is active. Ignore competing shortcuts during an active recording and show shortcut conflicts in Settings. Do not submit or follow focus into another app or window. If the original destination is no longer safe, keep the result available for Paste Last or Copy.

## Optional fallback per shortcut

Add an **If this engine fails** field to **Add Shortcut**, below the primary engine and model. Default: **Save to Recovery**. Optional: **Try another engine**, then select one different, compatible, configured engine connection and model. The same picker offers ready on-device models and enabled remote APIs or plugins. Before enabling a remote backup, show the destination and explain that it will receive the recording automatically on failure, including if the primary is local or the first API already received the audio. Require explicit permission per shortcut and reconfirm if the destination changes. Keep the normal offline shortcut independent.

Freeze the route, fallback preference, language, formatting and starting window at key-down. Pin an already focused editor immediately; if none was confirmed, allow a field in that window and document to be selected when recording stops. Run the selected primary route first. On a recognized failure such as a connection error, timeout or service outage, try the saved recording once with the selected backup. Show the engine switch; use the original shortcut’s dictionary and formatting. Do not fall back on cancellation or valid silence. If the backup is unavailable, incompatible, no longer approved, or known to be unreachable, use Recovery; do not gate all attempts on a generic internet check. Never run the two engines in parallel or silently send audio to a remote provider. If both attempts fail, use Recovery. This is still the original live dictation, so auto-paste only if enabled and the captured destination is still safe. A later manual retry from Recovery never auto-pastes.

Use one backup per shortcut, after an actual failure, not a global list or overlapping attempts. Add it only after both routes and manual Recovery are proven.

## Recover a failed dictation

- An offline shortcut works without internet once its model is ready. If an API transcription fails (no connection, timeout, or provider error), show the route and what happened. If the shortcut has no usable fallback or its fallback also fails, tell the user whether the audio was saved for Recovery. Treat the provider result as authoritative; do not block on a guess about internet access.
- Keep failed audio on this Mac, outside sync, in a small **Recovery** list in Settings. Proposed limit: three recordings for 24 hours, including across app restarts. Show expiry and allow **Discard**. Do not overwrite an earlier recording silently if the list is full. Never save cancelled takes or successful recordings in Recovery; remove recovered audio after success. Clearly report if saving the audio fails.
- Offer **Retry** for the original engine and **Choose Engine…** for a different one. When original upload approval is missing or revoked, Retry opens the picker instead of failing again. For a remote retry without standing approval, show the exact destination and use a single **Send & Retry** action for that recording only. Never upload automatically from Recovery or paste the result into another app.

## Auto-paste and Paste Last Dictation

- **Auto-paste** is on by default and configurable per shortcut. If an editor was already focused, keep it locked. Otherwise, you can focus an editor in the same app, window, and document while recording. The destination locks when you stop, before transcription starts. Do not refocus a field on the user's behalf. If auto-paste is off, skipped, or fails, dismiss the indicator quietly. Do not show a message or retry prompt. Leave the result ready for Paste Last without copying it.
- Register a separate, user-chosen **Paste Last Dictation** shortcut. It inserts the most recent successful result at the current cursor, even if the first paste already worked. It does not record again, call a provider, or send Return. If it cannot paste, tell the user how to retry or explicitly copy the result. Never use clipboard data as a substitute for a missing result.
- Use direct insertion only for a verified, visible native field that supports it. For browser editors, hidden input proxies, and custom editors, use one normal Command–V through the macOS session, after the shortcut keys are released and the focused destination is rechecked. Reserve Command–V itself for normal paste. Automatic fallback needs a stable window with a focused control or a document marker; explicit Paste Last can use a current window or focused control. When a browser exposes the web area and its URL, use those to identify the document instead of its mutable page title. Reject secure or known non-editable controls and check for intervening input when focus is unclear. Only single-line text is sent to an unverified field or terminal, where pasted newlines or control characters can submit input. Posting a paste event does not prove the app accepted it.
- For apps that require Command–V, stage text only during the paste. Mark that temporary entry as transient and app-generated so [compatible clipboard managers](https://nspasteboard.org/) skip it. Restore the previous clipboard even if insertion cannot be confirmed, as long as the clipboard is still ours. If the user copies something new, never overwrite it. A normal Command–V during staging waits until the original or newer clipboard is available; do not stage a transcript if the app cannot protect that shortcut. Use the configured Paste Last Dictation shortcut to repeat the latest result, or explicitly copy it. Only explicit Copy intentionally leaves the transcript on the clipboard. Keep the last transcript in memory only; the recovery list holds failed audio, not transcript history.

[Apple’s pasteboard change count](https://developer.apple.com/documentation/appkit/nspasteboard/changecount) supports checking whether clipboard contents changed.

## Quiet cancellation

In Press Start/Stop, a second press within 300 ms discards the take without starting transcription. Longer takes finish normally. If normal dictation returns no text, dismiss the indicator without a message and keep the previous Paste Last result. Show real errors and keep manual Recovery feedback.

Escape cancels a recording or transcription by default. Turn it off in General, alongside app-wide Paste Last Dictation and permissions. Escape and clicking the indicator both hide it immediately without a message or sound, do not paste or replace the last result, and do not add a Recovery item. An existing Recovery take is kept if its retry is cancelled. Escape passes through when idle, disabled, or editing a shortcut. Audio already sent to an API cannot be recalled.

## Engine choice and readiness

Each shortcut uses its workflow’s primary engine. Workflows shows the assignment and live dictation only while active. Keep backup and optional text controls under **More Options**. For a new or changed remote primary, show the exact destination and explain that saving authorizes uploads there. Keep the **Save Workflow** label the same for every engine, without a separate checkbox or dialog. An existing shortcut missing this approval shows **Finish Setup…** and does not record. Engines is a compact model catalog: built-in models show language-specific readiness and downloads, and added models show their plugin or connection name without listing workflow assignments. Opening the page does not run plugins, call an API, or start downloads. Apple Speech has two choices: **Standard** (`SpeechTranscriber`) and **Extended Languages** (`DictationTranscriber`). The labels do not change stored model IDs. The primary and backup pickers offer Apple Speech, configured connections, and verified local plugin downloads. A saved model that needs a download stays visible for that workflow without offering it to other workflows. **Get More Models…** opens Plugins without discarding the workflow draft. Show readiness and explicit download actions in the workflow editor before enabling a new or changed local primary. Users may save the workflow disabled. An unready backup is a warning, not a reason to block a ready primary. Do not silently disable existing workflows, change destinations, or download assets merely because a workflow is selected.

### Download and storage controls

Plugin titles identify the engine family (for example, **Parakeet** or **Cohere Transcribe (Local)**). Model names appear in model lists and next to the plugin name in workflow choices.

Apple Speech is the only built-in engine for new workflows. macOS manages its language files; cancelling asks macOS to stop and releasing a locale does not guarantee deletion. Catalog-installed Parakeet and Cohere Transcribe (Local) use explicit, signed-app-defined model data downloads. Models are installed, verified, and removed separately. Cohere Transcribe (Local) offers Transcribe 2 Nano, Transcribe 2 Q5_K and Q8_0, and the Q4_K, Q5_0, Q6_K, and Q8_0 variants of Transcribe 03-2026. Parakeet offers Ultra, TDT v3, Fluid Speech Pro, Fluid Speech Mini, TDT v2, and Nemotron 3.5 ASR Streaming. Custom model import is not supported. ExactWhisper runs every model after recording stops. The workflow language picker shows the selected model’s supported languages; the 03-2026 models require a language. Plugins → Installed manages model files; each workflow keeps its exact model choice, and downloading another model does not switch it. Cancel discards the unfinished transfer. Remove Download names workflows that use that model, leaves their choices intact, and does not remove other models. Existing Whisper workflows can keep using a valid cached model, and users can explicitly clear its storage. No new Whisper download is offered.

## Engine boundary

The host manages recordings and insertion. A manually installed manifest identifies a trusted separately installed executable. One invocation receives a versioned request containing only the temporary WAV path, optional language, and that connection's settings. It returns a single transcript or error. Bound execution time and output, delete working WAVs when finished unless a failed take is retained under the Recovery policy, and display a remote connection's destination before enabling it. Use the fixed-reply sample to test routing before adding a documented OpenAI-compatible speech example. Experimental Codex Dictation sends the selected workflow language as a hint, not a language lock. Automatic sends no hint.

### Plugin discovery and submissions

Plugins opens on a searchable Discover catalog with On-device and Network filters, Official and Community labels, and a separate Installed tab for setup, removal and manual manifest import. Official catalog plugins can be updated only when asked. Verify the new executable before switching, keep the installed connection and existing model IDs, and never change the audio destination or download models as part of an update. Existing API connections keep working. When OpenAI Compatible is installed, users can explicitly move a connection without changing its model, Keychain reference, saved audio approvals or workflow choices. The plugin supports multiple named connections with one or more manually entered transcription models each. Only the unchanged, verified first-party connector receives the selected connection’s endpoint and key over private stdin, after workflow approval. Manual and community v1 plugins don’t receive host credentials. The separate process is not a sandbox.

The [public plugin catalog](../PluginRegistry/README.md#public-catalog) uses source-only submissions in the main repo, maintainer-built Apple-notarized releases, and explicit installs from Discover. ExactWhisper plugins remain speech-to-text only and use its executable contract. Codex Dictation is a maintainer-published experiment in Discover. It uses a file-backed Codex sign-in and an unsupported endpoint, and still requires explicit workflow approval before sending audio. Its workflow language is a hint, not a lock. Manual imports remain separate.

## Dictionary boundary

Keep one Dictionary with **Wrong word** and **Correct word**. Apply user-approved replacements on this Mac after any engine returns text. Run longer phrases first, then let later rules see the result (for example, a second rule can fix a product name’s capitalization). Run each rule once and avoid expanding a spelling that’s already correct. Raw preserves formatting outside the matched text; Clean adjusts spacing and punctuation. No vocabulary is sent to providers.

Read and write FluidVoice-compatible `replacements` JSON and read older ExactWhisper personal backups. Import merges by default and previews conflicts; replacing the dictionary is explicit. Retired standalone words and pack settings are not applied.

## Acceptance

- Open Settings and see the Dock icon. Close Settings and verify the running app’s icon disappears while the same process and shortcuts stay active. Reopen via Finder/Spotlight and verify Settings and the icon return without a second process or window. Quit from Settings and verify it exits. No menu-bar status icon at any point.
- Use two shortcuts in Ghostty and TextEdit without changing settings in between. Confirm correct route, visible status, insertion without Return, and Copy when the focus changes. Cancel a take and confirm its WAV is deleted.
- Disconnect the network during an API take and confirm it can be recovered after restart. Verify explicit same-route retry and offline retry, no background upload or paste after retry, visible expiry, queue-full behavior, and cleanup on success/discard. Prove that a configured API outage can run an explicitly approved remote backup once, and that unapproved routes never receive audio. In Ghostty and TextEdit, test auto-paste off, repeat paste in a new field, rich clipboard restoration, and preserving a new copy made during paste. Only explicit Copy should leave dictation on the clipboard.
- Try English, French, Turkish, and mixed English/Turkish on local engines; record language or model limits rather than masking them with a network fallback.
- Import a personal dictionary and check the same replacement with a local engine and a plugin. Verify the original wording is kept if the workflow’s dictionary is off.

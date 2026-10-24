# Architecture and source map

[Home](../README.md) · [Getting started](getting-started.md) · [Contributing](../CONTRIBUTING.md)

MailTrans is a macOS menu bar application containing a MailKit reading extension. The application runs translation and cache-management work; the extension supplies reading content to Mail. The host follows Mail by itself, and an optional per-user watcher starts it with Mail, including after login.

## Message flow

```mermaid
flowchart LR
    Mail[Apple Mail] --> Extension[MailKit reading extension]
    Extension --> Language{Original body is Chinese?}
    Language -->|Yes| Original[Keep Mail's original view]
    Language -->|No| Cache[Temporary local MIME cache]
    Cache --> Pending[Durable translation request]
    Pending --> Host[Menu bar host / translation queue]
    Host --> Worker[Swift worker / Apple Translation]
    Worker --> Render[Translated MIME reading content]
    Render --> Mail
```

Original Simplified and Traditional Chinese bodies bypass cache reads/writes and host notifications. Detection uses visible body text, with a conservative Chinese-first-paragraph rule for replies containing English signatures or quotes.

For an untranslated English message the extension also writes a small `<key>.pending` marker containing only the detected language code and a modification time. This lets an automatic request survive the host not being resident when Mail renders the message. The host consumes pending requests in newest-first order, starts at most one translation at a time, and ignores non-English codes. Requests expire with the 30-minute cache lifetime and are removed once a translation is stored, the original is explicitly chosen, the message metadata is gone, or the cache is cleared. Other supported languages use the manual body control. The worker exchanges ordered text arrays over JSON with the host; it does not receive a whole MIME package. `TranslationProvider` separates engine integration from MIME parsing, but only `apple-local` is implemented. Per-segment language detection groups text by source language; segments whose language pair is installed are translated, while missing or unsupported pairs keep their original text with an inline note such as `〔原文保留：需要法语→中文语言包〕`. Only when no segment of a message is translatable does the worker report `model_missing` / `unsupported_language`, so the host can open language setup.

## Setup, controls, and bounded work

`MTSetupController` provides first-run and on-demand settings. `MTAppManagement` queries registration and model availability, manages the known per-user LaunchAgent without Python, and confirms the exact app path before uninstall. Mail's enabled checkbox still needs user confirmation. Lifecycle management refuses Downloads/translocated paths. During first-run setup the lifecycle option is pre-checked; completing setup installs the watcher, and an explicit uncheck completes setup without it.

The host persists `MTAutomaticTranslationEnabled` (default true). Pause cancels automatic work and keeps manual translation/cached switching available. The menu can cancel a running task or retry the exact last failed cached message. Error icons and tooltips expose failure; no mail content is logged.

`MTProcessRunner` handles nonblocking stdin/stdout, a 120-second translation deadline, an 8 MiB output cap, cancellation, and TERM→KILL escalation. Normal app shutdown also synchronously stops owned runners. Native language preparation has a separate 15-minute download window. A launch with `--mail-session` exits immediately if Mail is already gone; a manual launch with Mail closed stays available for setup.

## Original and translated views

`MIMECore` handles MIME structure, transfer encoding, character sets, visible HTML text, and temporary message state. A SHA-256 content key isolates each message.

- Translated content replaces selected visible text while retaining supported structure, links, image data, and attachments.
- Original display wraps the intact original MIME package with a separate HTML control part. It does not rebuild original body or attachment bytes, or write back to the mailbox.
- Automatic translation caches the translated reading view without activating it. The original remains visible until an explicit **翻译为中文** click; separate cache markers record an original choice, a translatable source, and an activated translation.
- **显示原文** activates the original view and invalidates queued or active results for that message, while retaining any completed translation for a later cached switch. Clear-cache and app-exit paths invalidate requests, preventing late results from restoring discarded translations.
- An already-active cached translation bypasses MIME parsing and language detection when Mail requests the reading view again. Mail still controls the reading-view reload itself, which can cause a brief redraw.
- Both views defer remote-content handling to Mail. No plugin-specific extra remote-image block is applied.

Signed/encrypted messages, unsafe parse results, and content above the documented limits are skipped.

### Reading-view recovery

Mail can restore a message before its MIME data is available, and it can leave a terminated extension process idle after the host restarts. The extension writes a content-free `.last-handled` timestamp only after it has produced or intentionally skipped a reading view. On launch the host checks that marker and the extension process; if either is missing it asks Mail to reload visible messages. When the extension process is gone, the host re-registers the enabled extension through `pluginkit` and reloads again. Recovery is bounded to six reloads, stops as soon as a handled message exists, and never re-enables an extension the user disabled.

## Lifecycle and process boundaries

The host owns its own lifetime. On launch it observes `NSWorkspace.runningApplications`; when Mail is no longer running it waits a short grace period, re-checking that Mail is still gone and that no settings window is visible, then terminates normally. A Mail-driven exit does not write the manual-quit suppression that would block the next session. A host opened manually while Mail is already closed stays running so setup can finish, and the next Mail exit still ends that session.

The optional per-user LaunchAgent runs `MailTransLifecycle`, an invisible watcher using KVO on `NSWorkspace.runningApplications`. It observes application state rather than polling email or reading message content. It starts the host when Mail starts, including at login, but the host's exit logic does not depend on it, so a missing or disabled watcher cannot leave a resident menu-bar process behind. A pending request recorded by the extension is picked up when the host next runs.

Session identity uses Mail's process ID and launch time. Manual quit suppresses watcher relaunch in that session; a new Mail session resets it. Async state transitions and launch callbacks are serialized on the main thread, including waiting for an old host to finish quitting before launching a replacement.

The host and helper share preferences through a common factory: the current app's own domain uses `standardUserDefaults`, and other contexts use a suite. A bundled app, nested helper, and CLI are tested as real separate processes; an unbundled single-process fixture is insufficient to verify this behavior.

## Source map

Sources live under [`Sources/`](../Sources/). Bundle identifiers and other internal IDs are retained for compatibility.

| File | Responsibility |
| --- | --- |
| `ProbeApp.m` | Menu bar UI, pending-request queue, Mail-following lifetime, worker calls, view switching, model preparation, and Mail refresh |
| `ProbeExtension.m` | MailKit reading extension, original preservation, reading content, pending requests, and host notifications |
| `MIMECore.h` / `MIMECore.m` | MIME/HTML parsing, text selection, controls, cache, pending requests, request invalidation, and queue |
| `TranslationProvider.swift` | Provider protocol and JSON input/output types |
| `TranslationWorker.swift` | Apple on-device engine and provider registry |
| `LanguageSetup.swift` | Native language-model preparation UI |
| `MailLifecycle.h` / `MailLifecycle.m` / `LifecycleMain.m` | Process observation, shared preferences, session suppression, and launch/quit handling |
| `MTProcessRunner.h` / `MTProcessRunner.m` | Bounded child-process I/O and cancellation |
| `MTSetupController.h` / `MTSetupController.m` | Native first-run/settings/help UI |
| `MTAppManagement.h` / `MTAppManagement.m` | Native lifecycle management and confirmed exact-app uninstall |
| `package_release.py` | Validated development app ZIP and checksum |
| `manage_lifecycle.py` | Enable, disable, and inspect the per-user watcher |
| `build.py` | Native checks, compilation, icon packaging, fixture generation, ad-hoc signing, and signature verification |
| `CoreTests.m` / `AppTests.m` / `ExtensionTests.m` | Synthetic MIME, host, and extension checks |
| `LifecycleTests.m` / `LifecycleFixture.m` | Real test-application lifecycle checks |
| `PreferencesFixture.m` / `verify_lifecycle_preferences.py` | Real cross-process preference sharing checks |
| `verify_worker.py` | Installed-worker translation, ordering, Chinese preservation, and error checks |

## Stable identifiers

| Item | Value |
| --- | --- |
| Host bundle ID | `local.codex.mailtranslationprobe` |
| Extension bundle ID | `local.codex.mailtranslationprobe.extension` |
| Watcher LaunchAgent | `local.codex.mailtranslationprobe.lifecycle` |
| Body-control URL scheme | `mailtranslationprobe` |
| Implemented translation provider | `apple-local` |

Body-control URLs use strictly validated actions and a 64-character SHA-256 message key. Changes to IDs, cache structure, or control URLs need a migration plan.

## Validation and history

See [CONTRIBUTING.md](../CONTRIBUTING.md) for checks appropriate to each change. A native build, real local-model execution, and Mail UI rendering are three distinct forms of verification.

Earlier local test records and lifecycle design notes are kept out of the repository as development history. They may describe older behavior or a particular test environment; current user documentation and source take precedence.

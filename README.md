在 Apple Mail 里按 ⌃⌘T 切换原文和中文译文。<br>
翻译使用 Apple 本机模型，邮件正文不发送到云翻译 API。<br>
[简体中文说明 → README.zh-CN.md](README.zh-CN.md)

<div align="center">
  <img src="assets/mail-translation-icon.png" width="112" alt="MailTrans app icon">
  <h1>MailTrans</h1>
  <p><strong>Read English emails in Chinese. Stay in Apple Mail.</strong></p>
  <p>A macOS MailKit extension powered by Apple's on-device Translation framework.</p>
  <p>
    <img src="https://img.shields.io/badge/version-0.11.1-2563eb" alt="Version 0.11.1">
    <img src="https://img.shields.io/badge/macOS-26.4%2B-111827" alt="macOS 26.4 or later">
    <img src="https://img.shields.io/badge/architecture-Apple%20Silicon-111827" alt="Apple Silicon">
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-16a34a" alt="MIT license"></a>
    <img src="https://img.shields.io/badge/status-experimental-f59e0b" alt="Experimental">
    <a href="https://github.com/luoshuang148/MailTrans/actions/workflows/ci.yml"><img src="https://github.com/luoshuang148/MailTrans/actions/workflows/ci.yml/badge.svg?branch=main" alt="Build and regressions"></a>
  </p>
  <p><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a></p>
  <p><a href="https://github.com/luoshuang148/MailTrans/releases/tag/v0.11.1">Pre-release</a> · <a href="docs/getting-started.md">Getting started</a> · <a href="CHANGELOG.md">Changelog</a> · <a href="https://github.com/luoshuang148/MailTrans/issues/new/choose">Report an issue</a> · <a href="CONTRIBUTING.md">Contribute</a></p>
</div>

![Illustrated MailTrans workflow using synthetic email content; not an application screenshot](docs/assets/mailtrans-overview.svg)

MailTrans translates email body text into **Simplified Chinese** inside Apple Mail's reading view. English emails show the original by default while a Chinese translation is prepared in the background; click to view the Chinese version. MailTrans uses Apple's local translation models and keeps the original mailbox message intact.

> **Development pre-release.** Download the app ZIP and SHA-256 checksum from [v0.11.1](https://github.com/luoshuang148/MailTrans/releases/tag/v0.11.1), or build from source. The app is ad-hoc signed and **not notarized**; macOS may block downloaded copies. Tested locally on Apple Silicon / macOS 26.4. Independent Mac installation remains unverified. See the [setup guide](docs/getting-started.md) and [compatibility checklist](docs/compatibility.md).

**Version status:** source **0.11.2 / build 13**; downloadable development pre-release **0.11.1 / build 12**. These are distinct; 0.11.2 has not been published. [0.11.2 release draft](docs/release-notes-v0.11.2.md).

The keyboard shortcut is available in the current source build. The downloadable v0.11.1 still uses inline controls.

## 为什么是 MailTrans / Why MailTrans

- **本机翻译 / On device:** uses Apple's downloaded models; MailTrans has no cloud translation API or project telemetry.
- **原文优先 / Original first:** keeps the original mailbox message intact and visible while a translation is prepared in the background.
- **保留结构 / Layout aware:** preserves HTML structure where supported; translated text can change wrapping and column widths.

## Features

| Feature | What to expect |
| --- | --- |
| Automatic English → Chinese | Open an English email; translation runs in the background and the original stays visible until you press **⌃⌘T**. |
| Keyboard switching | With one message selected in the Mail viewer, **Control–Command–T** switches between the original and Chinese. The first use may ask for Automation permission. |
| Chinese stays untouched | Original Simplified and Traditional Chinese emails stay as displayed by Mail. Chinese-first replies are preserved even with English signatures or quotes. |
| Layout preservation | Keeps HTML structure, tables, links, inline images, and attachment bytes where supported. Translated text can naturally change wrapping and column widths. |
| On-device translation | Uses Apple Translation with downloaded language models; there is no cloud translation provider or automatic cloud fallback. |
| Menu bar controls and setup | Pause automatic translation, cancel a task, retry the last failure, and open setup/help. The app follows Mail on its own and exits shortly after Mail quits; a recommended watcher also starts it with Mail. |

First-run setup works with Mail closed. Translation tasks have a 120-second timeout; cancellation and late-result protection preserve original content. Pausing automatic translation persists across launches and keeps manual translation available. The background app does not linger after Mail exits, and an extension-recorded request still triggers translation once it next runs.

The current translation target and interface controls are Chinese. Other source languages can be translated manually when supported by Apple's installed language models.

## Getting started

For the development app, download and extract the ZIP, move `MailTrans.app` to `/Applications`, and open it. First-run setup explains Mail activation, extension settings, language models, and automatic launch (recommended by default). See the [installation guide](docs/getting-started.md#install-and-enable).

To build from source, you need **Apple Silicon, macOS 26.4 or later, full Xcode at `/Applications/Xcode.app`, and Python 3**. The verified build environment uses Xcode 26.6 / macOS SDK 26.5; other toolchains are unverified.

```sh
git clone https://github.com/luoshuang148/MailTrans.git
cd MailTrans
python3 Sources/build.py
```

The build runs the native test suites, packages the extension and helpers, and creates an ad-hoc signed `outputs/MailTrans.app`. It does **not** install the app or enable background services.

Follow the [installation guide](docs/getting-started.md#install-and-enable) to place the app in `/Applications`, enable the Mail extension, and prepare language models. Please read the update steps first if MailTrans is already installed.

## How it works

1. A **MailKit reading extension** receives a message and preserves its original MIME content in a temporary local cache. For untranslated English mail it also records a small, content-free request so the work survives if the background app is not running. Original Chinese messages bypass this path.
2. The **menu bar app** picks up recorded requests and sends translatable body text to a **Swift translation worker** using Apple's on-device Translation framework.
3. The extension shows the translated reading content on demand. Press **⌃⌘T** again to return to Mail’s original reading view.

See [architecture and source map](docs/architecture.md) for MIME handling, pending requests, request cancellation, and the Mail-following lifecycle.

## Privacy and local data

- MailTrans has no cloud translation API, API key configuration, or telemetry. Language model preparation may require a download from Apple.
- The temporary cache can contain original message content **including attachments**, translations, and view state. It is stored in the extension's local container, not in the repository.
- Cache limits: **20 messages**, expiry after **30 minutes without use**, periodic cleanup while running, and clearing on normal app exit. After forced termination, cleanup happens on the next run. Pending translation requests contain only a language code and are removed with the message or cache, or after 30 minutes.
- **清空本地缓存** clears MailTrans's cache; it does not delete mailbox messages or downloaded language models. Mail may cache the currently open message again after a refresh.
- Remote images follow **Apple Mail's existing privacy settings**. Local translation does not make remote email content offline.

Read [cache details](docs/getting-started.md#cache-and-privacy) and the [security reporting policy](SECURITY.md). Use synthetic messages when reporting issues; never upload real email or cache files.

## Current limitations

- Translates body text only. Subjects, sender headers, image text, attachment contents, and code blocks are not translated.
- Signed/encrypted messages and messages that cannot be parsed safely are skipped. Limits are 10 MB per original message, 10,000 characters per text node, and 200,000 translatable characters per message.
- Short labels, specialized terms, and mixed-language messages may be imperfect. Compare with the original when needed. Segments whose language pair is not installed stay in the original with an inline note instead of failing the whole message.
- Translation runs one message at a time. Failed automatic tasks retain the original; manual retry is available.
- Intel Macs and older macOS releases are unsupported. Developer ID signing, notarization, and independent Mac installation have not been completed for this preview.

## Help and contribute

Check the [troubleshooting guide](docs/getting-started.md#troubleshooting), [open issues](https://github.com/luoshuang148/MailTrans/issues), or submit a [bug report / feature request](https://github.com/luoshuang148/MailTrans/issues/new/choose). Reports in English or Chinese are welcome.

Contributions to documentation, synthetic test cases, accessibility, compatibility testing, and the translation pipeline are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md) for build instructions and validation expectations.

## License

[MIT](LICENSE) © 2026 MailTrans contributors. MailTrans is an independent project and is not affiliated with or endorsed by Apple.

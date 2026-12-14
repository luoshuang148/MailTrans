<div align="center">
  <img src="assets/mail-translation-icon.png" width="92" alt="MailTrans">
  <h1>MailTrans</h1>
  <p><strong>Read email in Chinese in Apple Mail. Press ⌃⌘T to switch back to English.</strong></p>
  <p>
    <a href="https://github.com/luoshuang148/MailTrans/releases/download/v1.0.0/MailTrans-1.0.0-macos-arm64.zip"><strong>Download MailTrans 1.0.0 ↓</strong></a>
    · <a href="docs/getting-started.md#install-and-enable">Installation</a>
    · <a href="docs/getting-started.md#update">Updating</a>
    · <a href="README.md">简体中文</a>
  </p>
  <p>Apple Silicon · macOS 26.4 or later · On-device translation</p>
</div>

![A sample message before and after pressing Control–Command–T](docs/assets/mailtrans-overview.svg)

Open an English email and the original stays visible while MailTrans translates the body in the background. Press <kbd>⌃ Control</kbd> + <kbd>⌘ Command</kbd> + <kbd>T</kbd> for Simplified Chinese. Press again for the original. Chinese emails stay as received.

## First use

1. Extract the ZIP, move `MailTrans.app` to Applications and open it.
2. Enable **MailTrans** in **Mail → Settings → Extensions**.
3. In MailTrans, choose **准备英中语言包** if a download is needed, then **完成设置**. Select one English message in the Mail viewer and press **⌃⌘T**.

macOS may request Automation access so MailTrans can identify the selected message. The app is ad-hoc signed and **not notarized by Apple**. If macOS blocks it, [build from source](docs/getting-started.md#build-from-source).

## What to expect

- **Quiet translation.** A missing language pack leaves the original visible. Reading, switching and retrying never open the download window. Start downloads from the menu bar.
- **Familiar layout.** MailTrans keeps tables, links, inline images and attachments where possible. Translated text may wrap differently.
- **On-device processing.** Apple’s local models translate the body. MailTrans never sends it to a cloud translation service or rewrites the mailbox original. Clear the [temporary cache](docs/getting-started.md#cache-and-privacy) from the menu bar.

## Current limitations

Only the message body is translated. Subjects, text in images, attachments and code blocks stay unchanged. Signed, encrypted and oversized messages (over 10 MB) are skipped.

[Troubleshooting](docs/getting-started.md#troubleshooting) · [Changelog](CHANGELOG.md) · [Report an issue](https://github.com/luoshuang148/MailTrans/issues/new/choose) · [Contributing](CONTRIBUTING.md) · [MIT](LICENSE)

<div align="center">
  <img src="assets/mail-translation-icon.png" width="92" alt="MailTrans">
  <h1>MailTrans</h1>
  <p><strong>Read email in Chinese in Apple Mail. Press ⌃⌘T to switch back to English.</strong></p>
  <p>
    <a href="https://github.com/luoshuang148/MailTrans/releases/download/v1.1.0/MailTrans-1.1.0-macos-arm64.zip"><strong>Download MailTrans 1.1.0 ↓</strong></a>
    · <a href="#first-use">Installation</a>
    · <a href="README.md">简体中文</a>
  </p>
  <p>Apple Silicon · On-device translation</p>
</div>

![A sample message before and after pressing Control–Command–T](assets/mailtrans-overview.svg)

Open an English email and the original stays visible while MailTrans translates the body in the background. Press <kbd>⌃ Control</kbd> + <kbd>⌘ Command</kbd> + <kbd>T</kbd> for Simplified Chinese. Press again for the original. Chinese emails stay as received.

## First use

1. Extract the ZIP, move `MailTrans.app` to Applications and open it.
2. Enable **MailTrans** in **Mail → Settings → Extensions**.
3. In MailTrans, the English→Chinese language pack is prepared automatically on first launch. Confirm any system download prompt, then choose **完成设置**. Select one English message in the Mail viewer and press **⌃⌘T**.

macOS may request Automation access so MailTrans can identify the selected message. The app is ad-hoc signed and **not notarized by Apple**. If macOS blocks it, [build from source](#build-from-source).

## What to expect

- **Quiet translation.** A missing language pack leaves the original visible. Reading, switching and retrying never open the download window. Prepare other languages on demand from **下载其他语言包** in the menu bar, or retry English→Chinese preparation from **设置与帮助…**.
- **Familiar layout.** MailTrans keeps tables, links, inline images and attachments where possible. Translated text may wrap differently.
- **On-device processing.** Apple’s local models translate the body. MailTrans never sends it to a cloud translation service or rewrites the mailbox original. Clear the temporary cache from the menu bar.

## Current limitations

Only the message body is translated. Subjects, text in images, attachments and code blocks stay unchanged. Signed, encrypted and oversized messages (over 10 MB) are skipped.

## Build from source

With full Xcode and Python 3 installed, run this from the repository root.

```sh
python3 Sources/build.py
```

The build produces `outputs/MailTrans.app`.

[Report an issue](https://github.com/luoshuang148/MailTrans/issues/new) · [MIT](LICENSE)

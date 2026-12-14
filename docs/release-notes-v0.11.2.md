# MailTrans v0.11.2

- Press **⌃⌘T (Control–Command–T)** in the Mail viewer to switch between the original and Chinese translation. The reading pane no longer contains injected buttons. macOS may request Automation permission on first use.
- MailTrans follows Mail’s lifecycle and keeps automatic translation requests until the host is ready. Mixed-language messages translate segments whose language packs are installed.

在 Mail 阅读窗口中单选一封邮件，按 **⌃⌘T** 切换原文和译文。首次使用时，macOS 可能询问是否允许 MailTrans 控制“邮件”。

Development pre-release for Apple Silicon and macOS 26.4 or later. Build 13 is ad-hoc signed and not notarized. GitHub CI passed native regressions, app build and archive verification. End-to-end keyboard switching in Apple Mail remains unverified.

Download the ZIP and its matching checksum, then run:

```sh
shasum -a 256 -c MailTrans-0.11.2-macos-arm64-development.zip.sha256
```

[CI build and verification](https://github.com/luoshuang148/MailTrans/actions/runs/48590334080)

<div align="center">
  <img src="assets/mail-translation-icon.png" width="92" alt="MailTrans">
  <h1>MailTrans</h1>
  <p><strong>在 Apple Mail 里，按 ⌃⌘T 切换英文原文与中文译文。</strong></p>
  <p>
    <a href="https://github.com/luoshuang148/MailTrans/releases/download/v1.0.0/MailTrans-1.0.0-macos-arm64.zip"><strong>下载 MailTrans 1.0.0 ↓</strong></a>
    · <a href="docs/getting-started.zh-CN.md#安装与启用">安装指南</a>
    · <a href="docs/getting-started.zh-CN.md#更新">从旧版更新</a>
    · <a href="README.en.md">English</a>
  </p>
  <p>Apple Silicon · macOS 26.4 及以上 · 本机翻译</p>
</div>

![示例邮件的英文原文和中文译文对照，按 Control + Command + T 切换](docs/assets/mailtrans-overview.svg)

打开英文邮件时，MailTrans 先显示原文，在后台翻译正文。按 <kbd>⌃ Control</kbd> + <kbd>⌘ Command</kbd> + <kbd>T</kbd> 查看简体中文，再按一次切回原文。中文来信保持原样。

## 第一次使用

1. 下载并解压 ZIP，将 `MailTrans.app` 移到「应用程序」后打开。
2. 在「邮件 → 设置 → 扩展」中勾选 **MailTrans**。
3. 回到 MailTrans，按需下载英中语言包，点击「完成设置」。在邮件阅读窗口选中一封英文邮件，按 **⌃⌘T** 试试。

首次使用快捷键时，macOS 可能请求自动化权限，以便识别选中的邮件。应用采用临时签名，**未经 Apple 公证**。若系统阻止打开，可[从源码构建](docs/getting-started.zh-CN.md#从源码构建)。

## 翻译时会发生什么

- **缺少语言包时保留原文。** 阅读、切换和重试都不会弹出下载窗口。需要时可从菜单栏手动下载。
- **尽量保留排版。** 表格、链接、内嵌图片和附件保持原有结构。译文长度可能影响换行。
- **翻译在本机完成。** 翻译使用 Apple 本地模型，不向云端翻译服务发送正文，也不改写邮箱里的原件。可从菜单栏清空[临时缓存](docs/getting-started.zh-CN.md#缓存与隐私)。

只翻译正文，跳过签名、加密及超过 10 MB 的邮件。主题、图片文字、附件和代码块不翻译。

[常见问题](docs/getting-started.zh-CN.md#常见问题) · [更新记录](CHANGELOG.md) · [反馈问题](https://github.com/luoshuang148/MailTrans/issues/new/choose) · [参与贡献](CONTRIBUTING.md) · [MIT](LICENSE)

<p align="center">
  <img src=".github/img/icon.png" height="160" alt="Toolbox 图标">
</p>

# Toolbox

[English](README.md) | [简体中文](README.zh-CN.md)

一款 macOS 菜单栏工具箱。

<p align="center">
  <img src=".github/img/zh-CN/menu-bar-panel.png" height="272" alt="Toolbox 菜单栏面板">
</p>

## 功能

- **屏幕常亮**：让屏幕一直亮着，不自动熄屏。
- **显示隐藏文件**：在 Finder 中显示隐藏文件。
- **清洁模式**：锁定屏幕和键盘，方便清洁 Mac，点击“退出”即可解除。
- **保持唤醒**：屏幕照常熄灭，Mac 继续运行，MacBook 合盖也有效。
- **深色模式**：切换整个系统的浅色和深色外观。

另外还支持：

- 为每个功能设置快捷键（**设置 → 快捷键**）
- 选择哪些功能显示在菜单栏，并拖动调整顺序（**设置 → 功能**）

<p align="center">
  <img src=".github/img/zh-CN/settings-features.png" height="380" alt="功能设置">
</p>

## 安装

需要 macOS 14 或更高版本，支持 Apple 芯片和 Intel 处理器。

从 [Releases](https://github.com/itzLan1126/Toolbox/releases/latest) 下载 DMG，把 Toolbox 拖进“应用程序”文件夹。

> [!IMPORTANT]
> Toolbox 未经 Apple 公证，第一次打开时会被 macOS 拦截。在“终端”中运行下面的命令即可解决：
>
> ```sh
> xattr -dr com.apple.quarantine /Applications/Toolbox.app
> ```

## 常见问题

### 为什么需要“辅助功能”权限？

只有清洁模式需要，用来锁定屏幕和键盘。Toolbox 只会在你第一次开启清洁模式时请求。在 MacBook 上使用“保持唤醒”时，系统会单独请你允许 Toolbox 在后台运行。

### 更新后需要重新授予“辅助功能”权限吗？

不需要。每个版本都用同一张证书签名，macOS 会保留授权。

### 合上 MacBook 后，保持唤醒还有效吗？

有效。

选择“始终”或“插电时”后，如果出现授权提示，点“打开系统设置”，在“通用”→“登录项与扩展”（macOS 14 为“登录项”）的后台活动列表中开启提示里显示的应用。所选模式会自动生效；如果没有，重新打开 Toolbox 菜单即可。无需添加登录项。

如果更新包含新版辅助程序，macOS 可能会再次要求授权。按提示授权后，“保持唤醒”会自动恢复。

### 如何卸载？

先把“保持唤醒”设为“关闭”（让系统移除后台运行项），再关闭“显示隐藏文件”（否则 Finder 会一直显示隐藏文件）和“登录时启动”。最后退出 Toolbox，移到废纸篓即可。

## 开发

需要 Xcode 26（Swift 6.2）。

```sh
brew install xcodegen
xcodegen generate
open Toolbox.xcodeproj
```

云端编译使用 ad-hoc 签名。本地编译使用 `Config/Signing.local.xcconfig` 中设置的证书，确保该文件被 Git 忽略。

在 Xcode 中按 ⌘U 运行测试，或在命令行运行：

```sh
xcodebuild -project Toolbox.xcodeproj -scheme Toolbox test
```

## 致谢

- [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts)，作者 Sindre Sorhus
- [Sparkle](https://github.com/sparkle-project/Sparkle)，作者 Sparkle Project

## 许可证

[GPL-3.0](LICENSE)

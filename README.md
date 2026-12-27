<p align="center">
  <img src=".github/img/icon.png" height="160" alt="Toolbox icon">
</p>

# Toolbox

[English](README.md) | [简体中文](README.zh-CN.md)

A menu bar toolbox for macOS.

<p align="center">
  <img src=".github/img/en/menu-bar-panel.png" height="272" alt="Toolbox menu bar panel">
</p>

## Features

- **Keep Display On**: keeps your screen from turning off on its own.
- **Show Hidden Files**: shows hidden files in Finder.
- **Cleaning Mode**: locks the screen and keyboard so you can clean your Mac. Click Exit to unlock.
- **Keep Awake**: keeps your Mac running while the display turns off, even with your MacBook closed.
- **Dark Mode**: switches your whole Mac between light and dark.

Also:

- Keyboard shortcuts for each feature, set in **Settings → Shortcuts**
- Choose which features appear in the menu bar and drag to reorder them, in **Settings → Features**

<p align="center">
  <img src=".github/img/en/settings-features.png" height="410" alt="Features settings">
</p>

## Install

Requires macOS 14 or later. Supports Apple silicon and Intel processors.

Download the DMG from [Releases](https://github.com/itzLan1126/Toolbox/releases/latest) and drag Toolbox to Applications.

> [!IMPORTANT]
> Toolbox isn't notarized by Apple, so macOS blocks it the first time you open it. To fix this, run in Terminal:
>
> ```sh
> xattr -dr com.apple.quarantine /Applications/Toolbox.app
> ```

## FAQ

### Why does it ask for Accessibility permission?

Only Cleaning Mode needs it, to lock the screen and keyboard. Toolbox asks only the first time you turn on Cleaning Mode. Keep Awake on a MacBook asks separately for permission to run in the background.

### Do I have to grant Accessibility again after an update?

No. Every release is signed with the same certificate, so macOS keeps the permission.

### Does Keep Awake work when I close my MacBook?

Yes.

If prompted after choosing Always or Plugged In, click Open System Settings and turn on the app named in the prompt in the background activity list, under General → Login Items & Extensions (Login Items on macOS 14). Your choice applies automatically; if it doesn’t, reopen the Toolbox menu. You don’t need to add a login item.

If an update replaces the helper, macOS may require approval again. Approve when prompted, and Keep Awake resumes automatically.

### How do I uninstall?

First set Keep Awake to Off (so macOS removes its background task), then turn off Show Hidden Files (otherwise Finder keeps showing hidden files) and Launch at Login. Quit Toolbox and move it to the Trash.

## Development

Requires Xcode 26 (Swift 6.2).

```sh
brew install xcodegen
xcodegen generate
open Toolbox.xcodeproj
```

CI builds use ad hoc signing. Local builds use the certificate set in `Config/Signing.local.xcconfig`; make sure Git ignores this file.

Run the tests with ⌘U in Xcode, or from the command line:

```sh
xcodebuild -project Toolbox.xcodeproj -scheme Toolbox test
```

## Acknowledgements

- [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) by Sindre Sorhus
- [Sparkle](https://github.com/sparkle-project/Sparkle) by the Sparkle Project

## License

[GPL-3.0](LICENSE)

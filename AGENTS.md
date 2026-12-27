# AGENTS.md

## Build and run

Build with one shared cache, so every session builds incrementally:

```sh
xcodegen generate
xcodebuild -project Toolbox.xcodeproj -scheme Toolbox -configuration Debug \
  -derivedDataPath build/dd -clonedSourcePackagesDirPath build/spm build
```

Use the same two paths with `test`. The app lands in `build/dd/Build/Products/Debug/Toolbox.app`.

- `project.yml` is the source of truth: `Toolbox.xcodeproj`, `Info.plist`, and `Toolbox.entitlements` are generated from it.
- Quit the running Toolbox before testing a new build. Some features and settings are system-wide, so two copies interfere. The installed copy is usually running.

## Signing

- Keep the signing identity from `Config/` for any build that will be launched. macOS ties the Accessibility permission and Keep Awake's helper approval to it, so use `CODE_SIGNING_ALLOWED=NO` and ad-hoc builds only for compile checks.
- Debug uses the bundle ID `com.itzlan.Toolbox.debug` and Release uses `com.itzlan.Toolbox`, so their settings, permissions, and helpers are separate. When a permission gets stuck, fix the signature or reset the permission, and keep these IDs.
- `Config/Signing.local.xcconfig` holds the local certificate name and stays out of Git; CI has no such certificate and uses ad-hoc signing.

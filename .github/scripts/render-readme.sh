#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."

out=build/readme
mkdir -p "$out/en.lproj"
xcrun xcstringstool compile Toolbox/Resources/Localizable.xcstrings -o "$out"
sources=()
for file in Toolbox/Core/*.swift Toolbox/Features/*/*.swift Toolbox/UI/Alert.swift Toolbox/UI/MenuBar/*.swift \
    Helper/HelperProtocol.swift Helper/SleepControl.swift; do
    case "$file" in
        Toolbox/Core/ShortcutManager.swift|Toolbox/Core/Updater.swift) continue ;;
    esac
    sources+=("$file")
done
xcrun swiftc -module-cache-path build/modules -parse-as-library \
    "${sources[@]}" .github/scripts/render-readme.swift -o "$out/RenderMenu"

"$out/RenderMenu" -AppleLanguages '(en)'
"$out/RenderMenu" -AppleLanguages '(zh-Hans)'

# Both READMEs display the PNGs at half their pixel dimensions.
sips -g pixelHeight .github/img/{en,zh-CN}/menu-bar-panel.png |
    awk '/pixelHeight:/ { heights[++n] = $2 } END { exit !(n == 2 && heights[1] == heights[2]) }' ||
    { echo "README menu images must have the same height" >&2; exit 1; }

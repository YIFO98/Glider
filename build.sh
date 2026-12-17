#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"

app="$PWD/Glider.app"
sign_id="${CODESIGN_ID:--}"

if [[ -e "$app" && ( ! -d "$app/Contents/MacOS" || -L "$app" ) ]]; then
  print -u2 "Unexpected application path: $app"
  exit 1
fi

/usr/bin/plutil -lint Info.plist
/bin/mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

/usr/bin/xcrun swiftc -swift-version 5 -O -target arm64-apple-macos14.0 Sources/*.swift -o "$app/Contents/MacOS/Glider"
/bin/cp Info.plist "$app/Contents/Info.plist"

if [[ -f "Resources/AppIcon.icns" ]]; then
  /bin/cp "Resources/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
fi
for lproj in zh-Hans.lproj en.lproj; do
  if [[ -d "Resources/$lproj" ]]; then
    /bin/mkdir -p "$app/Contents/Resources/$lproj"
    /bin/cp -R "Resources/$lproj/." "$app/Contents/Resources/$lproj/"
  fi
done

if [[ "$sign_id" == "-" ]]; then
  /usr/bin/codesign --force --sign - "$app"
else
  /usr/bin/codesign --force --sign "$sign_id" --options runtime --timestamp=none "$app"
fi
/usr/bin/codesign --verify --strict --verbose=2 "$app"

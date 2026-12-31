#!/bin/zsh
# Build the Server Mode app with its Desktop widget, and put it in ~/Applications.
# Needs Xcode. Run it again after changing the code. To remove it, delete ~/Applications/Server Mode.app.
set -euo pipefail
cd "${0:A:h}"
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
app="$HOME/Applications/Server Mode.app"

xcodebuild -quiet -project ServerMode.xcodeproj -target "Server Mode" -configuration Release \
  SYMROOT="$build/products" OBJROOT="$build/objects" build
mkdir -p "$HOME/Applications"
rm -rf "$app"
ditto "$build/products/Release/Server Mode.app" "$app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app"
open -g "servermode://refresh"
echo "Installed. Right-click the Desktop, choose Edit Widgets, and search for Server Mode."

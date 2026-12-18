#!/bin/sh

# Builds the Courier Service template the way Xcode generates it: renders the template's
# NotificationService.swift and Info.plist into a notification service extension target that
# depends on courier-ios, then builds it for the iOS Simulator with warnings treated as errors.
#
#   sh ci/build.sh                              # latest courier-ios release, Swift 5 mode (Xcode's default)
#   sh ci/build.sh SWIFT_VERSION=6.0            # extra arguments are passed to xcodebuild
#   COURIER_IOS_VERSION=6.0.10 sh ci/build.sh   # pin a courier-ios version

set -eu
cd "$(dirname "$0")/.."

TEMPLATE="Courier Service.xctemplate"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Newest x.y.z tag, which is what "Up to Next Major Version" resolves to for a new install
VERSION=${COURIER_IOS_VERSION:-$(git ls-remote --tags --refs https://github.com/trycourier/courier-ios.git \
    | sed 's|.*refs/tags/||' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' \
    | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1)}
echo "courier-ios $VERSION"

cp -R ci/Harness.xcodeproj "$WORK/"
sed -i '' "s/__COURIER_IOS_VERSION__/$VERSION/" "$WORK/Harness.xcodeproj/project.pbxproj"

# Fill in the placeholders Xcode replaces when it creates the target
mkdir "$WORK/CourierService"
sed -e 's|___FILEHEADER___|  NotificationService.swift|' \
    -e 's|___FILEBASENAME___|NotificationService|g' \
    "$TEMPLATE/NotificationService.swift" > "$WORK/CourierService/NotificationService.swift"
{
    printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n<dict>\n'
    /usr/libexec/PlistBuddy -c 'Print :Definitions:Info.plist\:NSExtension' "$TEMPLATE/TemplateInfo.plist" \
        | sed 's|___VARIABLE_moduleNamePrefixForClasses:XML___|$(PRODUCT_MODULE_NAME).|'
    printf '</dict>\n</plist>\n'
} > "$WORK/Info.plist"
plutil -lint "$WORK/Info.plist" > /dev/null
if grep -q '___' "$WORK/CourierService/NotificationService.swift" "$WORK/Info.plist"; then
    echo "Unhandled template placeholder:" >&2
    grep -n '___' "$WORK/CourierService/NotificationService.swift" "$WORK/Info.plist" >&2
    exit 1
fi

xcodebuild build \
    -project "$WORK/Harness.xcodeproj" \
    -scheme CourierService \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$WORK/DerivedData" \
    CODE_SIGNING_ALLOWED=NO \
    "$@"

# The extension only loads if its principal class matches the class in the template
PRINCIPAL=$(/usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPrincipalClass' \
    "$WORK/DerivedData/Build/Products/Debug-iphonesimulator/CourierService.appex/Info.plist")
if [ "$PRINCIPAL" != "CourierService.NotificationService" ]; then
    echo "Unexpected NSExtensionPrincipalClass: $PRINCIPAL" >&2
    exit 1
fi
echo "Courier Service template builds cleanly against courier-ios $VERSION"

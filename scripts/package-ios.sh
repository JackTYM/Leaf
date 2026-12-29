#!/bin/bash
set -euo pipefail
mkdir -p packages
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
for name in Leaf Sprout; do
    if [[ $name == Leaf ]]; then
        source_app="_build/Applications/Feather.app"
    else
        source_app="$1/Build/Products/Release-iphoneos/Sprout.app"
    fi
    dest="$stage/$name/Payload/$name.app"
    mkdir -p "$stage/$name/Payload"
    ditto "$source_app" "$dest"
    for framework in "$dest"/Frameworks/*.framework; do
        if [[ -d "$framework" ]]; then
            codesign --force --sign - --timestamp=none "$framework"
        fi
    done
    codesign --force --sign - --timestamp=none "$dest"
    codesign --verify --deep --strict "$dest"
    ditto -c -k --norsrc --keepParent "$stage/$name/Payload" "packages/$name.ipa"
done

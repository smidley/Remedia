#!/bin/bash
#
# Remedia: build the Apple TV app, or the Vision Pro app, and send it to TestFlight.
#
#   Scripts/testflight.sh <build number>                    archive, sign, upload
#   Scripts/testflight.sh <build number> --local            archive and sign only; leaves the .ipa
#   Scripts/testflight.sh <build number> --vision --local   the same for the Vision Pro app
#   Scripts/testflight.sh <build number> --vision --upload  archive, sign and upload the Vision Pro app
#   Scripts/testflight.sh <build number> --rehearse         --local without the changelog and
#                                                           what-to-test guards, for a trial number
#
# The Vision Pro app shares the App Store record and bundle id; App Store Connect keeps a list of
# builds for each platform. Its build numbers come from the same counter as the Apple TV app's, a
# number never used for either, so each upload has its own changelog entry and testing text.
# The Vision Pro app is uploaded only when asked for in so many words: --vision stops unless
# --upload, --local or --rehearse is given. Its version is its own (MARKETING_VERSION of the
# Remedia Vision target), the version App Store Connect holds for visionOS.
#
# The build number must be higher than the last one uploaded. CHANGELOG.md must have its entry
# (what changed) and WHAT_TO_TEST.md its section (what to try). Needs the team's Apple ID
# signed in to Xcode. Output goes to build/testflight/ (gitignored).
#
# Why not a plain `xcodebuild archive`: automatic signing makes a development profile first,
# which needs an Apple TV registered on the team, and Xcode refuses a profile-free signature
# on a target that declares iCloud or an app group. A store profile needs no device. So the
# archive is built unsigned, its entitlements are put on with an ad hoc signature, and the
# export step re-signs it for App Store Connect with the store certificate and profiles.
#
set -euo pipefail
shopt -s nullglob
cd "$(dirname "$0")/.."

build=${1:?usage: Scripts/testflight.sh <build number> [--local|--rehearse] [--vision [--upload]]}
destination=upload
rehearse=
vision=
upload=
for flag in "${@:2}"; do
    case $flag in
        --local) destination=export ;;
        --rehearse) destination=export; rehearse=1 ;;
        --vision) vision=1 ;;
        --upload) upload=1 ;;
        *) echo "Unknown option $flag" >&2; exit 1 ;;
    esac
done
if [ -n "$vision" ]; then
    [ "$destination" = export ] || [ -n "$upload" ] || {
        echo "The Vision Pro app is uploaded only with --upload: give --upload, --local or --rehearse." >&2; exit 1; }
    [ "$destination" = upload ] || [ -z "$upload" ] || { echo "--upload and --local or --rehearse: pick one." >&2; exit 1; }
    scheme="Remedia Vision" platform=visionOS entitlements=RemediaVision/RemediaVision.entitlements out=build/testflight-vision
else
    [ -z "$upload" ] || { echo "--upload is for the Vision Pro app; the Apple TV app uploads without it." >&2; exit 1; }
    scheme=Remedia platform=tvOS entitlements=Remedia/Remedia.entitlements out=build/testflight
fi
# The app is Remedia only: nothing in the tree names the app it began as. The old name stays where
# the app reads what older builds saved (OldNames.swift and its test), and in the two lists of
# words the translations and the docs are checked against. The pattern is spelled so it does not
# find itself.
named=$(git grep -n -i 'riv[u]let' -- . ':!RemediaCore/Remedia/OldNames.swift' ':!RemediaTests/Unit/OldNamesTests.swift' \
    | grep -v -E '^Scripts/translate\.py:[0-9]+:OTHERS = |^Scripts/docs-site\.py:[0-9]+:KEPT_OUT = ' || true)
[ -z "$named" ] || {
    echo "These lines name the app Remedia began as:" >&2
    echo "$named" | head -20 >&2
    exit 1
}
# The repository is public: nothing in it reads like a private conversation. The check prints the
# lines that do and stops the script.
python3 Scripts/public-check.py
# Every build has its entry in the changelog, written before the build is made. A rehearsal's
# number is never uploaded, and has none.
if [ -n "$rehearse" ]; then
    echo "Rehearsal: build $build is not checked against CHANGELOG.md and WHAT_TO_TEST.md."
else
    grep -q "^## Build $build " CHANGELOG.md || {
        echo "CHANGELOG.md has no entry for build $build. Write it first: what changed." >&2
        exit 1
    }
    # And its section of what to test, which is the text TestFlight shows. This stops the script
    # when the section is missing, empty or over Apple's 4,000 characters, and says which.
    python3 Scripts/what-to-test.py "$build" > /dev/null
fi
# Every string in the catalogs has every language (Scripts/translate.py says what is missing and
# how to add it). Asked here, before the long archive, and again after it for the code's strings.
python3 Scripts/translate.py --check
team=$(grep -m1 -o 'DEVELOPMENT_TEAM = [A-Z0-9]*' Remedia.xcodeproj/project.pbxproj | awk '{print $3}')
archive=$out/Remedia.xcarchive
# The packages come from a folder of this script's own, kept from one build to the next, and not
# from the one Xcode keeps for this project. Other worktrees build branches that pin another
# version of the engine, from that folder or a copy of it, and a folder two builds share is
# checked out back and forth under both. An empty folder is filled on the first run, which takes
# a while: copy one in to save that (`cp -Rc <a SourcePackages folder> build/packages`).
packages=build/packages
app=$archive/Products/Applications/Remedia.app

rm -rf "$out"
mkdir -p "$out"

echo "Archiving build $build (several minutes; log in $out/archive.log)"
xcodebuild archive -project Remedia.xcodeproj -scheme "$scheme" -configuration Release \
    -destination "generic/platform=$platform" -archivePath "$archive" \
    -clonedSourcePackagesDirPath "$packages" -onlyUsePackageVersionsFromResolvedFile \
    CURRENT_PROJECT_VERSION="$build" CODE_SIGNING_ALLOWED=NO \
    > "$out/archive.log" 2>&1 || { grep -E "error:|ARCHIVE FAILED" "$out/archive.log" | head -20; exit 1; }

# The app offers every profile picture it holds. A picture taken out of the tree can stay in
# Xcode's build folder, which the archive is made in and which nothing empties: the archive's app
# has to hold the tree's pictures and no other.
held=$(cd "$app" && printf '%s\n' RemediaProfile-*.png)
wanted=$(cd Remedia/Remedia/ProfilePictures && printf '%s\n' RemediaProfile-*.png)
[ "$held" = "$wanted" ] || {
    echo "The archive's app does not hold the tree's profile pictures (< the app, > the tree):" >&2
    diff <(echo "$held") <(echo "$wanted") >&2 || true
    echo "Delete ArchiveIntermediates in Xcode's build folder for this project, then run this again." >&2
    exit 1
}
# A string the code shows that no catalog holds would be shown in English in every language, and
# a command-line build adds none to a catalog. The archive's own list of the code's strings says
# whether there is one: `Scripts/translate.py --adopt --built <the folder>` then lists it, and it
# is translated like any other.
intermediates=$(grep -m1 -o '/[^ "]*/Intermediates\.noindex/ArchiveIntermediates' "$out/archive.log" || true)
[ -d "$intermediates" ] || { echo "Could not find the archive's intermediates in $out/archive.log, to check the code's strings." >&2; exit 1; }
python3 Scripts/translate.py --check --built "$intermediates"

# The target's entitlements file with its build variables filled in, as a signed build has them.
stamp() { # <bundle> <entitlements file>
    local id entitlements
    id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Info.plist")
    entitlements=$out/$(basename "$1").entitlements
    sed -e "s/\$(TeamIdentifierPrefix)/$team./g" \
        -e "s/\$(CFBundleIdentifier)/$id/g" \
        -e 's/\$(APPATTEST_ENVIRONMENT)/production/g' "$2" > "$entitlements"
    if grep -q '\$(' "$entitlements"; then
        echo "A build variable in $2 is not filled in. Add it to stamp() in $0." >&2
        exit 1
    fi
    /usr/libexec/PlistBuddy -c "Add :application-identifier string $team.$id" \
        -c "Add :com.apple.developer.team-identifier string $team" "$entitlements"
    codesign --force --sign - --entitlements "$entitlements" "$1"
}

# Inside out: codesign will not sign a bundle whose nested code is unsigned.
for framework in "$app"/Frameworks/*.framework; do
    codesign --force --sign - "$framework"
done
for extension in "$app"/PlugIns/*.appex "$app"/Extensions/*.appex; do
    name=$(basename "$extension" .appex)
    stamp "$extension" "$name/$name.entitlements"
done
stamp "$app" "$entitlements"

cat > "$out/export.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key><string>app-store-connect</string>
	<key>destination</key><string>$destination</string>
	<key>signingStyle</key><string>automatic</string>
	<key>teamID</key><string>$team</string>
	<key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
EOF

echo "Signing for App Store Connect ($destination)"
# The export signs in with the Apple account saved in Xcode, which cannot be read while the
# screen is locked. Tried locked on 2026-11-10, it failed with "Failed to Use Accounts" and the
# account was gone from Xcode afterwards, to be added again by hand. So wait for the unlock.
locked() { ioreg -n Root -d1 -a | grep -A1 CGSSessionScreenIsLocked | grep -q "<true/>"; }
if locked; then echo "The screen is locked. Waiting for the unlock before signing in to Apple."; fi
while locked; do sleep 20; done
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$out" \
    -exportOptionsPlist "$out/export.plist" -allowProvisioningUpdates

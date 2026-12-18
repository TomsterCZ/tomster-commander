#!/bin/zsh
# Publishes a GitHub release. Run: ./release.sh X.Y.Z
# Needs: a CHANGELOG.md section for the version, a clean tree on main, and `gh` logged in.
set -e
cd "$(dirname "$0")"
V="$1"
[[ "$V" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || { echo "usage: ./release.sh X.Y.Z"; exit 1; }
[[ "$(git branch --show-current)" == main ]] || { echo "Switch to main first"; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "Commit your changes first"; exit 1; }
git rev-parse -q --verify "refs/tags/v$V" >/dev/null && { echo "Tag v$V already exists"; exit 1; }
NOTES="$(awk -v v="## [$V]" 'index($0, v)==1 {on=1; next} /^## \[/ {on=0} on' CHANGELOG.md)"
[[ -n "$NOTES" ]] || { echo "No CHANGELOG.md section for $V"; exit 1; }

PB=/usr/libexec/PlistBuddy
if [[ "$($PB -c 'Print CFBundleShortVersionString' Info.plist)" != "$V" ]]; then
  $PB -c "Set CFBundleShortVersionString $V" Info.plist
  $PB -c "Set CFBundleVersion $(( $($PB -c 'Print CFBundleVersion' Info.plist) + 1 ))" Info.plist
  git commit -qm "Release $V" Info.plist
fi

# the release notes carry the time of each version
if grep -qE "^## \[$V\] - [0-9-]+$" CHANGELOG.md; then
  sed -i '' -E "s/^(## \[$V\] - [0-9-]+)$/\1 $(date +%H:%M)/" CHANGELOG.md
  git commit -qm "Time of release $V" CHANGELOG.md
fi

./build.sh --no-install
# the web page tells how big the app is
du -sk "build/Tomster Commander.app" | awk '{printf "%d MB\n", ($1 + 512) / 1024}' > page/size.txt
git add page/size.txt
git diff --cached --quiet || git commit -qm "Size of $V"

ZIP="build/Tomster-Commander-$V.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "build/Tomster Commander.app" "$ZIP"

git tag -a "v$V" -m "Tomster Commander $V"
git push origin main "v$V"
gh release create "v$V" "$ZIP" --title "Tomster Commander $V" --notes "$NOTES"

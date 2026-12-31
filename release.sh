#!/bin/bash
set -euo pipefail

# ./release.sh VERSION NOTES.md [--publish]
# No remote writes without --publish. Existing tags and releases are immutable here.
cd "$(dirname "$0")"
version=$(cat VERSION)
[[ $# -ge 2 && $# -le 3 && "$1" == "$version" && "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && -s "$2" ]] || {
    echo 'Usage: ./release.sh <version matching VERSION> <notes file> [--publish]' >&2
    exit 2
}
[[ -z "${3:-}" || "$3" == --publish ]] || exit 2
tag="v$version"
repo=stepan163s/orivo
[[ -z "$(git status --porcelain --untracked-files=normal)" ]] || { echo 'Commit changes before release' >&2; exit 1; }
[[ "$(git branch --show-current)" == main ]]
head=$(git rev-parse HEAD)
if [[ "${3:-}" == --publish ]]; then
    [[ "$(git ls-remote origin refs/heads/main | cut -f1)" == "$head" ]] || {
        echo 'Push the reviewed commit before publishing' >&2
        exit 1
    }
fi
tags=$(git ls-remote --tags --refs origin)
printf '%s\n' "$tags" | python3 -c '
import sys,re
v=lambda a:tuple(map(int,a.split(".")))
if any(v(x)>=v(sys.argv[1]) for x in re.findall(r"refs/tags/v([0-9]+\.[0-9]+\.[0-9]+)$",sys.stdin.read(),re.M)):
    sys.exit("Version must exceed every existing tag")
' "$version"
if gh release view "$tag" -R "$repo" >/dev/null 2>&1; then exit 1; fi

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
swift test -c release
./package.sh
codesign --verify --deep --strict Orivo.app
swiftc Sources/Orivo/UI/Library/LampaResources.swift Tests/LampaSmoke.swift -o .build/check-lampa
.build/check-lampa Orivo.app
minimum=$(plutil -extract LSMinimumSystemVersion raw Orivo.app/Contents/Info.plist)
signer=.build/artifacts/sparkle/Sparkle/bin/sign_update
signature=$("$signer" -p Orivo.dmg)
"$signer" --verify Orivo.dmg "$signature"
python3 - "$version" "$minimum" "$signature" "$2" <<'PY'
import sys, pathlib, xml.etree.ElementTree as ET, email.utils
version, minimum, signature, notes=sys.argv[1:]
ns="http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle",ns)
sp="{"+ns+"}"
feed=ET.parse("appcast.xml")
channel=feed.find("channel")
item=ET.Element("item")
channel.insert(0,item)
ET.SubElement(item,"title").text="Orivo "+version
ET.SubElement(item,"pubDate").text=email.utils.formatdate(usegmt=True)
ET.SubElement(item,sp+"minimumSystemVersion").text=minimum
ET.SubElement(item,"description").text=pathlib.Path(notes).read_text()
ET.SubElement(item,"enclosure",{"url":f"https://github.com/stepan163s/orivo/releases/download/v{version}/Orivo.dmg",sp+"version":version,sp+"shortVersionString":version,sp+"edSignature":signature,"type":"application/octet-stream","length":str(pathlib.Path("Orivo.dmg").stat().st_size)})
ET.indent(feed)
feed.write(".build/appcast.xml", encoding="utf-8", xml_declaration=True)
PY
[[ "${3:-}" == --publish ]] || { echo 'Verified locally. Nothing published.'; exit 0; }
[[ "$(git rev-parse HEAD)" == "$head" && -z "$(git status --porcelain)" ]]
gh release create "$tag" Orivo.dmg -R "$repo" --target "$head" --title "Orivo $version · macOS $minimum+" --notes-file "$2"
curl -fsSL --retry 3 "https://github.com/$repo/releases/download/$tag/Orivo.dmg" | cmp - Orivo.dmg
cp .build/appcast.xml appcast.xml
git commit --only -m "Publish Sparkle feed for $tag" -- appcast.xml
git push origin HEAD:main

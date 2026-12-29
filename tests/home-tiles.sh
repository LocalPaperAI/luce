#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# CI does not have firmware. Exercise the exact awk invocation with the host
# or BusyBox shell, including both forms of the editor label.
if [ "$#" -eq 0 ]; then
    node tests/home-layout.cjs
    program=$(cat ui/HomeTiles.awk)
    for copies in 1 2; do
        label='TranslationsModel.getDefineLocalize(label)'
        {
            echo "$label"
            if [ "$copies" = 2 ]; then echo "$label"; fi
        } > "$tmp/labels"
        TILE_FILE=QMenuItemAllowEmptyComp.qml \
            awk "$program" "$tmp/labels" > "$tmp/result"
        [ "$(grep -c 'localIcon' "$tmp/result")" -eq "$copies" ]
    done
    # Exercise the actual delegate binding against both lighting modes.
    echo 'property var iconSource: []' > "$tmp/icon"
    TILE_FILE=QMenuItemAllowEmpty.qml awk "$program" "$tmp/icon" > "$tmp/delegate"
    # Verify AllMenuPage{1,2,3}Display dataChanged + HomeTiles.qml refresh sync for Phone Projection -> Apple CarPlay
    grep -q 'onDataChanged: if (customTiles) customTiles.refresh(AppHomeModel)' ui/HomeTiles.awk
    grep -q 'page.setProperty(idx, "iconN", iN)' ui/HomeTiles.qml
    grep -q 'page.setProperty(idx, "label", lbl)' ui/HomeTiles.qml
    node - "$tmp/delegate" <<'JS'
const assert = require('node:assert/strict')
const source = require('node:fs').readFileSync(process.argv[2], 'utf8')
const expression = source.match(/property string tileIcon: (.*)/)[1]
const model = {localIcon: 'day.png', nightIcon: 'night.png', AppHomeModel: {}}
const icon = () => require('node:vm').runInNewContext(expression, model)
model.AppHomeModel.dayLightSuffix = '#GUI_DAY'
assert.equal(icon(), 'day.png')
model.AppHomeModel.dayLightSuffix = '#GUI_NIGHT'
assert.equal(icon(), 'night.png')
model.nightIcon = ''
assert.equal(icon(), 'day.png')
delete model.localIcon
assert.equal(icon(), '')
JS
    exit 0
fi
stock=$1
main=HomeScreen/QHMI_HomeScreenMain_Advanced.qml
menu=component/QMenuPageNoDrag.qml
editor=component/QCustomizedMenuListAllowEmpty.qml
mkdir "$tmp/in" "$tmp/out"
cp -R "$stock/HomeScreen" "$stock/component" "$tmp/in/"
owner=luce
sh scripts/patch_home_qml.sh "$stock/$menu" "$tmp/in/$menu" \
    "$stock/$main" "$tmp/in/$main" file:///rw_data/luce/ui
sh ui/HomeTiles.sh prepare "$tmp/in" "$tmp/out"
for path in "$main" "$editor"; do
    [ "$(grep -cF 'function prepareTiles()' "$tmp/out/$path")" = 1 ]
    [ "$(grep -cF 'HomeLuce.rows(' "$tmp/out/$path")" = 1 ]
done
# Reject a firmware variant missing the expected editor save path.
sed 's/saveAllMenuDB/unknownSave/g' "$stock/$editor" > "$tmp/in/$editor"
if sh ui/HomeTiles.sh prepare "$tmp/in" "$tmp/reject" 2>"$tmp/log"; then
    echo "Unexpectedly accepted an unsupported editor" >&2
    exit 1
fi
grep -q 'saveAllMenuDB' "$tmp/log"
echo "Home tile integration passed for $owner"

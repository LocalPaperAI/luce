#!/bin/sh
# Run after the project's normal app loaders. Only publish a complete Home layer.
# "prepare" also works against a private host copy, without any mounts.
set -eu
action=$1
owner=luce
ui=$(dirname "$0")
home=${2:-/app/share/AppHomeScreen/qml_eco3.0}
stage=${3:-/run/$owner/home-tiles/${home##*/}}
main=HomeScreen/QHMI_HomeScreenMain_Advanced.qml
files="component/QMenuItemNoDragComp.qml
component/QMenuItemAllowEmpty.qml
component/QMenuItemAllowEmptyComp.qml
component/QCustomizedMenuListAllowEmpty.qml
HomeScreen/Screen_HomeScreen_AllMenus_Rearrange_Adv.qml
$main"
ours() {
    [ -f "$1" ] && [ "$(head -n 1 "$1")" = "// EcoHomeTiles v2 $owner" ]
}

remove_layer() {
    failed=0
    for rel in $files; do
        if ours "$home/$rel"; then
            umount "$home/$rel" || failed=1
        fi
    done
    return "$failed"
}

case "$action" in
    stop) remove_layer; exit 0 ;;
    start)
        if ours "$home/$main"; then exit 0; fi
        if grep -q '^[[:space:]]*import .* as HomeLuce$' "$home/$main"; then exit 0; fi
        ;;
    prepare) ;;
    *) exit 2 ;;
esac

[ "$(grep -cF "_itemID === 99003)" "$home/$main")" = 3 ] || exit 1

for name in HomeTiles.qml HomeTilePage.qml HomeLayout.js HomeLuce.js HomeTiles.awk; do
    [ -s "$ui/$name" ] || exit 1
done
# The firmware BusyBox 1.23.2 aborts even for a trivial "awk -f" script.
program=$(cat "$ui/HomeTiles.awk")
mkdir -p "$stage/HomeScreen" "$stage/component"
for rel in $files; do
    TILE_FILE="${rel##*/}" \
        awk "$program" "$home/$rel" > "$stage/$rel.new"
    mv "$stage/$rel.new" "$stage/$rel"
done
[ "$action" = start ] || exit 0

mkdir -p /rw_data/eco-home-tiles
chmod 755 "$stage" "$stage/HomeScreen" "$stage/component"
chmod 644 "$stage"/*/*.qml
if command -v chsmack >/dev/null 2>&1; then
    for path in "$stage" "$stage"/* "$stage"/*/*.qml /rw_data/eco-home-tiles; do
        chsmack -a "_" "$path"
    done
fi
mounted=""
rollback() {
    for rel in $mounted; do umount "$home/$rel" || true; done
}
trap rollback EXIT
for rel in $files; do
    mount --bind "$stage/$rel" "$home/$rel"
    mounted="$rel $mounted"
done
trap - EXIT

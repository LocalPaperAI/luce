#!/bin/sh
# Pure POSIX sh runtime QML patcher for luce Home Screen tile (ID 99003) & LuceApp.qml overlay.
# Zero BusyBox awk bugs, zero Python required; works standalone OR stacked cleanly on ioniqApp!
# Usage: patch_home_qml.sh <src_menu_qml> <out_menu_qml> <src_home_qml> <out_home_qml> <ui_base_url>
set -eu

SRC_MENU="$1"
OUT_MENU="$2"
SRC_HOME="$3"
OUT_HOME="$4"
UI_BASE="$5"

# 1. Patch QMenuPageNoDrag.qml -> add luce tile in next available invisible slot
if grep -q "LUCE_HOME_TILE_START" "$SRC_MENU"; then
    cp "$SRC_MENU" "$OUT_MENU"
else
    did_prop=0
    did_tile=0
    : > "$OUT_MENU"
    while IFS= read -r line || [ -n "$line" ]; do
        printf '%s\n' "$line" >> "$OUT_MENU"
        if [ "$did_prop" -eq 0 ] && [ "$line" = "    property var pageModel" ]; then
            did_prop=1
            cat <<'EOF' >> "$OUT_MENU"
    /* === LUCE_HOME_TILE_START === */
    property bool enableLuceTile: false
    property int luceTileSlot: -1
    function recomputeLuceSlot() {
        luceTileSlot = -1;
        if (!enableLuceTile || !pageModel) return;
        var cnt = 0;
        if (typeof pageModel.count === "number") cnt = pageModel.count;
        else if (typeof pageModel.length === "number") cnt = pageModel.length;
        var skipA = (typeof ioniqControlSlot === "number") ? ioniqControlSlot : -1;
        var skipB = (typeof ioniqTermSlot === "number") ? ioniqTermSlot : -1;
        var skipC = (typeof heyIoniqTileSlot === "number") ? heyIoniqTileSlot : -1;
        for (var i = 0; i < cnt; i++) {
            var it = (typeof pageModel.get === "function") ? pageModel.get(i) : pageModel[i];
            var vis = (it && it.visible === true);
            if (!vis && i !== skipA && i !== skipB && i !== skipC) {
                luceTileSlot = i;
                break;
            }
        }
    }
    Connections {
        target: root
        ignoreUnknownSignals: true
        onPageModelChanged: root.recomputeLuceSlot()
        onEnableLuceTileChanged: root.recomputeLuceSlot()
    }
    /* === LUCE_HOME_TILE_END === */
EOF
        elif [ "$did_tile" -eq 0 ] && [ "$line" = "        property bool atPressState: true" ]; then
            did_tile=1
            cat <<EOF >> "$OUT_MENU"
        property bool isLuceTile: root.enableLuceTile && !(model.visible === true) && (root.luceTileSlot === index)
        function claimLuceSlotIfFree() {
            if (!root.enableLuceTile || (model.visible === true)) return;
            var sA = (typeof root.ioniqControlSlot === "number") ? root.ioniqControlSlot : -1;
            var sB = (typeof root.ioniqTermSlot === "number") ? root.ioniqTermSlot : -1;
            var sC = (typeof root.heyIoniqTileSlot === "number") ? root.heyIoniqTileSlot : -1;
            if (root.luceTileSlot === sA || root.luceTileSlot === sB || root.luceTileSlot === sC) {
                root.luceTileSlot = -1;
            }
            if (index === sA || index === sB || index === sC) return;
            if (root.luceTileSlot === -1 || index < root.luceTileSlot) {
                root.luceTileSlot = index;
            }
        }
        Item {
            id: luceHomeTile
            anchors.fill: parent
            visible: itemContent.isLuceTile
            z: 21
            Component.onCompleted: itemContent.claimLuceSlotIfFree()
            Timer {
                id: luceSlotClaimTimer
                interval: 150
                repeat: false
                running: root.enableLuceTile && !(model.visible === true)
                onTriggered: itemContent.claimLuceSlotIfFree()
            }
            Q_ThemeImage {
                anchors.centerIn: parent
                themeSource: defineModel.home_bg_icon_n
            }
            Q_ThemeImage {
                anchors.fill: parent
                themeSource: root.imageP
                fillMode: Image.TileHorizontally
                visible: luceTileMa.pressed && luceTileMa.containsMouse
            }
            Image {
                id: luceTileIcon
                anchors.top: parent.top
                anchors.topMargin: 51
                anchors.horizontalCenter: parent.horizontalCenter
                width: 99
                height: 99
                smooth: true
                source: "$UI_BASE/icon_luce.png"
            }
            QText {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: luceTileIcon.bottom
                anchors.verticalCenterOffset: 38
                width: parent.width - 10
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                color: HomeThemeHelper.normalTextColor
                font.pixelSize: 39
                lineHeightMode: Text.FixedHeight
                lineHeight: 39
                text: "luce"
            }
            MouseArea {
                id: luceTileMa
                anchors.fill: parent
                enabled: itemContent.isLuceTile
                onClicked: {
                    QML_Handler.qmlSendEvtKey(HMIEVENTS.EVT_HOME_SOUND_BEEP_PLAY)
                    root.itemClicked(99003, false)
                }
            }
        }
EOF
        fi
    done < "$SRC_MENU"
    [ "$did_prop" -eq 1 ] && [ "$did_tile" -eq 1 ] || exit 2
fi

# 2. Patch QHMI_HomeScreenMain_Advanced.qml -> add luceAppOpen + itemID 99003 + fullscreen Loader
if grep -q "LUCE_HOME_LOADER_START" "$SRC_HOME"; then
    cp "$SRC_HOME" "$OUT_HOME"
else
    # Find line number of final closing brace '}'
    last_brace="$(grep -n '^[[:space:]]*}[[:space:]]*$' "$SRC_HOME" | tail -n 1 | cut -d: -f1)"
    [ -n "$last_brace" ] || exit 3

    did_root=0
    did_page=0
    did_click=0
    lineno=0
    : > "$OUT_HOME"
    while IFS= read -r line || [ -n "$line" ]; do
        lineno=$((lineno + 1))
        if [ "$lineno" -eq "$last_brace" ]; then
            cat <<EOF >> "$OUT_HOME"
    /* === LUCE_HOME_LOADER_START === */
    Loader {
        id: luceAppLoader
        anchors.fill: parent
        z: 9998
        active: luceAppOpen
        visible: luceAppOpen
        source: luceAppOpen ? "$UI_BASE/LuceApp.qml" : ""
    }
    Connections {
        target: luceAppLoader.item
        ignoreUnknownSignals: true
        onCloseRequested: luceAppOpen = false
    }
    /* === LUCE_HOME_LOADER_END === */
EOF
            printf '%s\n' "$line" >> "$OUT_HOME"
            continue
        fi

        case "$line" in
            *"QML_Handler.qmlSendEvtKey(HMIEVENTS.EVT_MAIN_LIST_ITEMCLICKED, _itemID)"*)
                did_click=$((did_click + 1))
                cat <<EOF >> "$OUT_HOME"
                        if (_itemID === 99003) {
                            luceAppOpen = true
                        } else {
$line
                        }
EOF
                continue
                ;;
        esac

        printf '%s\n' "$line" >> "$OUT_HOME"

        if [ "$did_root" -eq 0 ] && [ "$line" = "QRootScreen {" ]; then
            did_root=1
            printf '    property bool luceAppOpen: false\n' >> "$OUT_HOME"
        elif [ "$line" = "                    pageIndex: allMenuIndex" ]; then
            did_page=$((did_page + 1))
            printf '                    enableLuceTile: (allMenuIndex === totalPagesNormalMode - 1)\n' >> "$OUT_HOME"
        elif [ "$line" = "        onRequestUpdatePageIndexChanged: {" ]; then
            printf '            luceAppOpen = false\n' >> "$OUT_HOME"
        fi
    done < "$SRC_HOME"
    [ "$did_root" -eq 1 ] && [ "$did_page" -ge 1 ] && [ "$did_click" -ge 1 ] || exit 4
fi

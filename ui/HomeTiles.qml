import QtQuick 2.0
import "HomeLayout.js" as Layout

QtObject {
    id: tiles
    property HomeTilePage total: HomeTilePage {}
    property HomeTilePage edit1: HomeTilePage {}
    property HomeTilePage edit2: HomeTilePage {}
    property HomeTilePage edit3: HomeTilePage {}
    property HomeTilePage view1: HomeTilePage {}
    property HomeTilePage view2: HomeTilePage {}
    property HomeTilePage view3: HomeTilePage {}
    property var edit: [edit1, edit2, edit3]
    property var view: [view1, view2, view3]
    property int pages: 0
    property int cells: 12
    property string path
    property bool loading: false
    property var home: null
    signal loaded()

    function rebuild(model, width, apps) {
        if (loading) return false
        cells = width
        var profile = [model.vehicleVariant, model.region, model.ecoType, width]
        path = "file:///rw_data/eco-home-tiles/layout-" + profile.join("-") + ".json"
        loading = true
        var saved = Layout.readOrder(path, function() {
            tiles.loading = false
            tiles.loaded()
        })
        if (!saved) return false
        loading = false
        var list = model.listHomePage, rows = []
        for (var i = 0; i < list.length; i++) rows.push(Layout.snapshot(list[i]))
        total.updateData(Layout.arrange(rows, apps, saved, cells, view.length))
        display()
        return true
    }

    function display() {
        pages = 1
        for (var i = 0; i < view.length; i++) {
            var page = total.rows.slice(i*cells, (i+1)*cells)
            for (var j = 0; j < page.length; j++)
                if (page[j].visible) pages = i+1
            view[i].updateData(page)
        }
        for (var p = 0; p < view.length; p++) view[p].last = p+1 >= pages
    }

    function refresh(model) {
        // Stock services can enable/disable an item or swap its label/icon
        // (for example Phone Projection -> Apple CarPlay / Android Auto) while Home is visible.
        var list = model.listHomePage, byId = {}
        for (var i = 0; i < list.length; i++) byId[list[i].itemID] = list[i]
        for (var j = 0; j < total.count; j++) {
            var row = total.rows[j], item = byId[row.itemID]
            if (!item || row.itemID < 0) continue
            var page = view[Math.floor(j / cells)]
            var idx = j % cells
            row.tonedown = !!item.tonedown
            row.visible = !!item.visible
            row.isAVSelected = !!item.isAVSelected
            page.setProperty(idx, "tonedown", row.tonedown)
            page.setProperty(idx, "visible", row.visible)
            page.setProperty(idx, "isAVSelected", row.isAVSelected)
            if (!row.localIcon) {
                var lbl = item.label || ""
                var iN = item.iconN || "", iP = item.iconP || "", iF = item.iconF || "", iD = item.iconD || ""
                if (row.label !== lbl) { row.label = lbl; page.setProperty(idx, "label", lbl) }
                if (row.iconN !== iN) { row.iconN = iN; page.setProperty(idx, "iconN", iN) }
                if (row.iconP !== iP) { row.iconP = iP; page.setProperty(idx, "iconP", iP) }
                if (row.iconF !== iF) { row.iconF = iF; page.setProperty(idx, "iconF", iF) }
                if (row.iconD !== iD) { row.iconD = iD; page.setProperty(idx, "iconD", iD) }
            }
        }
    }

    function resetLayout() { Layout.saveOrder(path, []) }
    function save() {
        var ids = []
        for (var i = 0; i < total.count; i++) ids.push(Layout.key(total.rows[i]))
        Layout.saveOrder(path, ids)
    }
}

.pragma library

function key(item) { return item.layoutKey || item.itemID }

// Input rows belong to Home. Never mutate, reuse as blanks, or delete hidden functions.
function arrange(stock, apps, saved, width, maxPages) {
    var pool = [], seen = {}, rows = [], i, item
    for (i = 0; i < stock.length; i++) {
        item = stock[i]
        if (item.itemID < 0) continue
        if (seen[item.itemID]) throw Error("Duplicate Home ID " + item.itemID)
        seen[item.itemID] = true
        if (item.visible || item.visibleForEdit) pool.push(item)
    }
    for (i = 0; i < apps.length; i++) {
        item = apps[i]
        if (seen[item.itemID]) throw Error("Home ID in use " + item.itemID)
        seen[item.itemID] = true
        pool.push(item)
    }
    if (width <= 0 || pool.length > width * maxPages) throw Error("Home grid full")
    var removed = false, occupied = pool.length
    for (i = 0; i < saved.length && rows.length < width * maxPages; i++) {
        var index = -1
        for (var j = 0; j < pool.length; j++)
            if (key(pool[j]) === saved[i]) { index = j; break }
        if (index < 0 && saved[i] !== -1) removed = true
        rows.push(index < 0 ? null : pool.splice(index, 1)[0])
    }
    while (rows.length && !rows[rows.length-1]) rows.pop()
    for (i = 0; i < rows.length && pool.length; i++)
        if (!rows[i]) rows[i] = pool.shift()
    rows = rows.concat(pool)
    // On removal, fold overflow back into unused cells. An intentional
    // move into an empty cell must survive an ordinary restart.
    if (removed && rows.length > width * 2 && occupied <= width * 2) {
        var overflow = rows.slice(width * 2).filter(function(row) { return !!row })
        rows.length = width * 2
        for (i = 0; i < rows.length && overflow.length; i++)
            if (!rows[i]) rows[i] = overflow.shift()
    }
    var capacity = Math.max(2, Math.ceil(rows.length / width)) * width
    for (i = 0; i < capacity; i++) {
        if (!rows[i]) rows[i] = {itemID:-1, label:"Empty", visible:false, visibleForEdit:false}
        rows[i].pos = i
        rows[i].isEditingVisible = editingVisible
    }
    return rows
}
function editingVisible() { return this.visible || this.visibleForEdit }
function snapshot(a) {
    return {itemID:a.itemID, label:a.label, visible:!!a.visible, visibleForEdit:!!a.visibleForEdit,
            tonedown:!!a.tonedown, isAVSelected:!!a.isAVSelected, isdummy:false,
            iconN:a.iconN || "", iconP:a.iconP || "", iconF:a.iconF || "", iconD:a.iconD || "",
            localIcon:a.localIcon || "", nightIcon:a.nightIcon || "", pos:a.pos || 0}
}

// Share the most recent order between the grid and editor in this QML engine.
// Qt 5.4's file backend is asynchronous. Serialize saves and coalesce quick drops.
var orders = {}
var pending = {}
function readOrder(path, ready) {
    if (orders[path]) return orders[path]
    var req = new XMLHttpRequest()
    req.onreadystatechange = function() {
        if (req.readyState !== XMLHttpRequest.DONE) return
        if (!orders[path]) {
            var ids = []
            try {
                if (req.responseText && req.responseText.length <= 1024)
                    ids = JSON.parse(req.responseText)
            } catch (e) { console.warn("Invalid Home layout", e) }
            orders[path] = Array.isArray(ids) && ids.length <= 36 ? ids : []
        }
        ready()
    }
    req.open("GET", path)
    req.send()
    return null
}
function saveOrder(path, ids) {
    orders[path] = ids
    if (pending[path]) return
    var req = new XMLHttpRequest()
    pending[path] = req
    req.onreadystatechange = function() {
        if (req.readyState !== XMLHttpRequest.DONE) return
        delete pending[path]
        if (req.status >= 400) console.warn("Could not save Home layout", req.status)
        if (orders[path] !== ids) saveOrder(path, orders[path])
    }
    req.open("PUT", path)
    req.send(JSON.stringify(ids))
}

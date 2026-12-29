import QtQuick 2.0
import "HomeLayout.js" as Layout

// The stock drop algorithm compares object identity across the page and total models.
ListModel {
    property var rows: []
    property bool allMenuScreenOwner: true
    property bool last: false
    property bool first: false
    function setIsLastPage(value) { last = value }
    function setIsFirstPage(value) { first = value }
    function isLastPage() { return last }
    function isFirstPage() { return first }
    function getItem(i) { return rows[i] }
    function getCount() { return count }
    function resetData() { clear(); rows = [] }
    function updateData(items) {
        resetData()
        rows = items.slice()
        for (var i=0; i<rows.length; i++) append(Layout.snapshot(rows[i]))
    }
    function removeIcon(i) { rows.splice(i,1); remove(i) }
    function addRow(i, item) { rows.splice(i,0,item); insert(i,Layout.snapshot(item)) }
    function moveIcon(from, to, n) {
        if (from === to || n !== 1 || from < 0 || to < 0 || from >= count || to >= count) return
        rows.splice(to,0,rows.splice(from,1)[0])
        move(from,to,1)
    }
}

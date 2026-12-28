const assert = require('node:assert/strict')
const test = require('node:test')
const fs = require('node:fs')
const vm = require('node:vm')
function load(name) {
    const context = {}
    const code = fs.readFileSync(__dirname + '/../ui/' + name + '.js', 'utf8')
    vm.runInNewContext(code.replace('.pragma library', ''), context)
    return context
}
const layout = load('HomeLayout')
const provider = load('HomeLuce')
const tile = itemID => ({itemID, visible: true, label: String(itemID)})
const stock = n => Array.from({length: n}, (_, i) => tile(i))
const apps = [101, 102, 103].map(tile)
const ids = rows => Array.from(rows, r => r.itemID)
const grid = (rows, saved = [], extra = apps) =>
    layout.arrange(rows.map(layout.snapshot), extra.map(layout.snapshot), saved, 12, 3)

test('24 tiles fit, tile 25 opens the third page', () => {
    const first = grid(stock(21))
    assert.equal(first.length, 24)
    const next = grid(stock(22), ids(first))
    assert.equal(next.length, 36)
    assert.equal(next[24].itemID, 21)
    assert.equal(grid(stock(33))[35].itemID, 103)
    assert.throws(() => grid(stock(34)), /full/)
})
test('cross-page moves and deliberate gaps survive rebuilding', () => {
    const moved = ids(grid(stock(24)))
    ;[moved[4], moved[26]] = [moved[26], moved[4]]
    ;[moved[24], moved[33]] = [moved[33], moved[24]]
    const result = grid(stock(24), moved)
    assert.deepEqual(ids(result), moved)
    assert.equal(result[4].itemID, 103)
    assert.equal(result[33].itemID, 101)
})
test('removal folds page three into available slots without moving a pinned tile', () => {
    const moved = ids(grid(stock(24)))
    ;[moved[4], moved[26]] = [moved[26], moved[4]]
    const smaller = ids(grid(stock(15), moved))
    assert.equal(smaller.length, 24)
    assert.equal(smaller[4], 103)
    assert.deepEqual(smaller.filter(id => id >= 0).sort(), ids(stock(15).concat(apps)).sort())
})
test('hidden rows stay reserved and duplicate IDs are rejected', () => {
    const hidden = Object.freeze({itemID: 103, visible: false})
    assert.throws(() => grid([hidden]), /in use/)
    assert.throws(() => grid(stock(1), [], [tile(9), tile(9)]), /in use/)
    assert.throws(() => grid([tile(1), tile(1)]), /Duplicate/)
    assert.equal(ids(grid([hidden], [], [])).includes(hidden.itemID), false)
})
test('a removed app leaves other positions intact', () => {
    const saved = ids(grid(stock(15)))
    const result = ids(grid(stock(15), saved, apps.slice(1)))
    assert.deepEqual(result.slice(15,18), [-1,102,103])
})

test('a malformed order cannot duplicate rows or add unknown tiles', () => {
    const result = ids(grid(stock(3), [1, 1, 999999, 101, 102, 103]))
    assert.deepEqual(result.filter(id => id >= 0).sort(), ids(stock(3).concat(apps)).sort())
})

test('fast drops coalesce and the editor sees the latest order immediately', () => {
    const requests = []
    layout.XMLHttpRequest = class {
        open(method, path) { this.method = method; this.path = path }
        send(body) { this.body = body; requests.push(this) }
        complete() { this.readyState = 4; this.onreadystatechange() }
    }
    layout.XMLHttpRequest.DONE = 4
    const path = 'file:///test-layout.json'
    layout.saveOrder(path, [1,2,3])
    layout.saveOrder(path, [3,2,1])
    layout.saveOrder(path, [2,3,1])
    assert.equal(requests.length, 1)
    assert.deepEqual(layout.readOrder(path), [2,3,1])
    requests[0].complete()
    assert.equal(requests.length, 2)
    assert.equal(requests[1].body, '[2,3,1]')
    requests[1].complete()
})

test('eight-slot grids grow at 17 and keep cross-page drops', () => {
    const small = (n, saved) => layout.arrange(stock(n), apps.map(layout.snapshot), saved || [], 8, 3)
    assert.equal(small(13).length, 16)
    const saved = ids(small(14))
    assert.equal(saved.length, 24)
    ;[saved[0], saved[16]] = [saved[16], saved[0]]
    assert.deepEqual(ids(small(14, saved)), saved)
    assert.throws(() => small(22), /full/)
})

test('luce has one stable tile in Home and the editor', () => {
    for (const home of [{}, null]) {
        const rows = provider.rows(home, [])
        assert.deepEqual(ids(rows), [99003])
        assert.equal(rows[0].label, 'luce')
        assert.ok(rows[0].localIcon.endsWith('/icon_luce.png'))
    }
})

test('Home and the editor use the same theme and Kia night variant', () => {
    const themes = [
        [['-gui:1'], '_new2'],
        [['-gui:2'], '_genesis'],
        [['-gui:1', '-by:1'], '_kia'],
        [['-gui:3', '-by:1'], '_kia_day']
    ]
    for (const [args, suffix] of themes) {
        const row = provider.rows({}, args)[0]
        assert.ok(row.localIcon.endsWith('icon_luce' + suffix + '.png'))
        assert.equal(provider.rows(null, args)[0].localIcon, row.localIcon)
        assert.equal(layout.snapshot(row).nightIcon.endsWith('_kia_night.png'), suffix === '_kia_day')
    }
})

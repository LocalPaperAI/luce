# Literal, counted edits against the unit's own Home QML. Abort the entire
# generation on an unfamiliar layout. No firmware files in the release.
function edit(needle, replacement, expected,    at, matches, rest, result) {
    rest = source
    while ((at = index(rest, needle)) != 0) {
        result = result substr(rest, 1, at - 1) replacement
        rest = substr(rest, at + length(needle))
        matches++
    }
    if (matches != (expected ? expected : 1)) {
        print FILENAME ": unexpected count for " needle > "/dev/stderr"
        exit 1
    }
    source = result rest
}
function after(needle, text) { edit(needle, needle "\n        " text) }

function init(editor,    anchor, handler, guard, code, connectHome) {
    handler = editor ? "constructMenuModel()" : "constructMenuModel(); homePageItem = getModelList()"
    if (!editor) connectHome = "                tileSource.home = root\n"
    guard = editor ? "!useHomeTiles || " : ""
    anchor = "    function constructMenuModel(){"
    code = "    property var customTiles: null\n" \
           "    property var tileSource: null\n" \
           "    function prepareTiles() {\n" \
           "        customTiles = null\n" \
           "        if (" guard "listType !== AppHome_Enum.E_LIST_ALL_MENUS || (nbrItemsPerPage !== 8 && nbrItemsPerPage !== 12)) return\n" \
           "        try {\n" \
           "            if (!tileSource) {\n" \
           "                var module = Qt.createComponent(\"file:///rw_data/" owner "/ui/HomeTiles.qml\")\n" \
           "                if (module.status !== Component.Ready) throw Error(module.errorString())\n" \
           "                tileSource = module.createObject(root)\n" connectHome \
           "                tileSource.loaded.connect(function() { " handler " })\n" \
           "            }\n" \
           "            var apps = []\n" \
           "            // Home tile providers\n" \
           "            if (tileSource.rebuild(AppHomeModel, nbrItemsPerPage, apps)) customTiles = tileSource\n" \
           "        } catch (e) { console.warn(\"Home tiles\", e) }\n" \
           "    }\n"
    if (editor) code = "    property bool useHomeTiles: false\n" code
    code = code anchor
    if (editor) code = code "\n        prepareTiles()"
    edit(anchor, code)
}

function main(    key, syncConn) {
    init(0)
    after("AppHomeModel.prepareAdvancedDisplayList(nbrItemsPerPage);", "prepareTiles()")
    key = "AppHomeModel.checkTotalPageFromMD()"
    edit("var index = " key, "var index = customTiles ? customTiles.pages : " key)
    after("function getPageDisplayListModel(index)\n    {", "if (customTiles) return customTiles.view[index]")
    after("AppHomeModel.updateItemTonedown(listItem, itemCount, itemTonedown)", "if (customTiles) customTiles.refresh(AppHomeModel)")
    after("AppHomeModel.updateItemVisible(itemId, visible)", "if (customTiles) customTiles.refresh(AppHomeModel)")
    after("console.log(\"[3] Not allmenu owner -> ignore.\")", "    if (customTiles) customTiles.refresh(AppHomeModel)")
    # AppHomeScreen::slotCPPlayStatus -> updateMainListByitemID emits dataChanged on AllMenuPage{1,2,3}Display
    # without emitting requestUpdateAllMenu/updateItemVisible. Listen directly so Phone Projection swaps live to CarPlay/AA.
    syncConn = "    Connections { target: typeof AllMenuPage1Display !== \"undefined\" ? AllMenuPage1Display : null; ignoreUnknownSignals: true; onDataChanged: if (customTiles) customTiles.refresh(AppHomeModel) }\n" \
               "    Connections { target: typeof AllMenuPage2Display !== \"undefined\" ? AllMenuPage2Display : null; ignoreUnknownSignals: true; onDataChanged: if (customTiles) customTiles.refresh(AppHomeModel) }\n" \
               "    Connections { target: typeof AllMenuPage3Display !== \"undefined\" ? AllMenuPage3Display : null; ignoreUnknownSignals: true; onDataChanged: if (customTiles) customTiles.refresh(AppHomeModel) }\n"
    edit("    Connections {\n        target: AppHomeModel", syncConn "    Connections {\n        target: AppHomeModel")
}

function editor(    key) {
    init(1)
    edit("var listMenus = lstModel", "var listMenus = customTiles ? customTiles.total.rows : lstModel")
    key = "(root.customTiles ? root.customTiles.total : AllMenuTotal)"
    edit("(AllMenuTotal)", "(" key ")", 3)
    edit("pageModel: AllMenuTotal", "pageModel: " key)
    edit("var listMenus = AllMenuTotal", "var listMenus = " key)
    edit("AllMenuTotal.getItem(i)", key ".getItem(i)", 2)
    key = "AppHomeModel.updateAllMenuTotal();"
    edit(key, "if (!customTiles) " key)
    key = "AppHomeModel.updateDisplayList(nbrItemsPerPage)"
    edit(key, "if (customTiles) customTiles.display(); else " key, 3)
    key = "AppHomeModel.saveAllMenuDB(isAllMenuScreen);"
    edit(key, "if (root.customTiles) root.customTiles.save(); else " key)
    after("function getPageListModel(index, isEdit)\n    {", "if (customTiles) return (isEdit ? customTiles.edit : customTiles.view)[index]")
    after("function resetAllPages()\n    {", "if (customTiles) return")
    key = "checkList.insert(checkList.getCount(), item)"
    edit(key, "if (customTiles) checkList.addRow(checkList.getCount(), item); else " key, 2)
    edit("(!isFullMode || !isWideScreen) && currentPageIndex === 2",
         "(!isFullMode || !isWideScreen || (customTiles && totalPagesDisplay === 3)) && currentPageIndex === 2")
}
function advanced(    key) {
    key = "(AppHomeModel.isWideScr) ? 2 : 3"
    edit("maxNumPages: " key, "useHomeTiles: true\n            maxNumPages: customTiles ? Math.max(2, Math.ceil(customTiles.total.count / nbrItemsPerPage)) : (" key ")")
    after("onSetDefaultHomeMenuChanged: {", "    if (menuList.customTiles) menuList.customTiles.resetLayout()")
}

function icon(    cond, key, copies) {
    cond = "(typeof localIcon !== \"undefined\" && localIcon !== \"\")"
    if (file != "QMenuItemAllowEmptyComp.qml") {
        key = "property var iconSource: "
        # Bind to Home's live day/night property, including during a drag.
        edit(key, "property string tileIcon: " cond " ? (nightIcon && AppHomeModel.dayLightSuffix === \"#GUI_NIGHT\" ? nightIcon : localIcon) : \"\"\n    " \
                  key "tileIcon ? [tileIcon, tileIcon, tileIcon, tileIcon] : ")
    }
    if (file != "QMenuItemAllowEmpty.qml") {
        key = "TranslationsModel.getDefineLocalize(label)"
        # Eco has separate day and night labels. New 2.0 and Genesis share one.
        copies = 1
        if (file == "QMenuItemAllowEmptyComp.qml" && index(substr(source, index(source, key) + length(key)), key))
            copies = 2
        edit(key, "(" cond " ? label : " key ")", copies)
    }
}

# A second provider can reuse the same grid and editor. Each loader adds
# its own rows and disables its fixed slot only while the new grid is active.
function register(    marker, call) {
    marker = "            // Home tile providers"
    call = "            apps = apps.concat(HomeLuce.rows(tileSource.home, Qt.application.arguments))"
    edit(marker, call "\n" marker)
    source = "import \"file:///rw_data/" owner "/ui/HomeLuce.js\" as HomeLuce\n" source
}

BEGIN {
    owner = "luce"
    file = ENVIRON["TILE_FILE"]
}
NR == 1 && /^\/\/ EcoHomeTiles v2 / { stacked = 1; next }
{ source = source $0 "\n" }
END {
    isMain = file == "QHMI_HomeScreenMain_Advanced.qml"
    isEditor = file == "QCustomizedMenuListAllowEmpty.qml"
    if (!stacked) {
        if (isMain) main()
        else if (isEditor) editor()
        else if (file == "Screen_HomeScreen_AllMenus_Rearrange_Adv.qml") advanced()
        else icon()
    }
    if (isMain || isEditor) {
        if (stacked && !sub(/\/rw_data\/[a-z]+\/ui\/HomeTiles.qml/, "/rw_data/" owner "/ui/HomeTiles.qml", source)) exit 1
        register()
    }
    if (isMain) {
        key = "enableLuceTile: "
        edit(key "(allMenuIndex", key "!customTiles && (allMenuIndex", 3)
    }
    print "// EcoHomeTiles v2 " owner
    printf "%s", source
}

.pragma library

function rows(home, args) {
    var base = "file:///rw_data/luce/ui/icon_luce"
    var kia = args.indexOf("-by:1") >= 0
    var skin = kia ? "_kia_day" : ""
    if (args.indexOf("-gui:1") >= 0) skin = kia ? "_kia" : "_new2"
    if (args.indexOf("-gui:2") >= 0) skin = "_genesis"
    return [{
        itemID: 99003,
        label: "luce",
        localIcon: base + skin + ".png",
        nightIcon: skin === "_kia_day" ? base + "_kia_night.png" : "",
        visible: true,
        visibleForEdit: true
    }]
}

# Moving Home tiles

The luce tile appears in **Edit Home icons**.
Hold an icon and drag it to a slot. Hold it at the edge to move between pages.

| Grid | Third page starts at | Capacity |
| --- | --- | --- |
| 6 × 2 | 25 tiles | 36 tiles |
| 4 × 2 | 17 tiles | 24 tiles |

Home saves the order in `/rw_data/eco-home-tiles/layout-*.json` for each
vehicle, region, Eco type and grid width. Removing the runtime mounts
brings back the original layout. If the firmware's Home editor differs
from the supported versions, the original fixed tile stays available.

Run `sh tests/home-tiles.sh` for the layout tests. To check a firmware
dump, pass the path to its Home QML directory as the first argument.

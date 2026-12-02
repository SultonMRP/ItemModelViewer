# ItemModelViewer

In-game 3D model browser for **WotLK 3.3.5a** (`## Interface: 30300`). Search client `.m2` assets by name, preview them, and send `.morph <id>` at your target.

## Install

Extract the `ItemModelViewer` folder into `Interface\AddOns` (the zip already has that folder at the root).

Optional:

- **WeakAuras** + **WeakAurasModelPaths** — name list to search
- **ModelPathLookup** with `AllModelData.lua` — fills Model ID from path

## Commands

| Command | Effect |
| --- | --- |
| `/imv` | Open the viewer |
| `/modelviewer` | Same |
| `/imv bone` | Open and search |

## Use

- Type a name or a numeric id, press Search
- Click a row to preview
- Drag to rotate, Shift-drag to move, mouse wheel to scale
- Scale 100% is auto-fit (10%–1000%)
- **List valid Model ID entries** hides rows with no id
- **.morph** sends the GM command at your current target (needs an id in the box)

## License

Use and change it as you like. Author: SultonMRP, Cursor Grok.

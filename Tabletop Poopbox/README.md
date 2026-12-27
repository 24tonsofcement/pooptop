# Tabletop Poopbox

An original Godot 4 tabletop sandbox prototype. The project is supplied as editable source, not a precompiled release.

## Open the project

1. Extract the entire ZIP into a writable folder.
2. Install Godot 4.3 or later (standard GDScript edition). No add-ons are required.
3. In the Godot Project Manager, choose **Import**, select the extracted `project.godot`, and open the project.
4. Press **F6** with the main scene open or **F5** to launch the project. Let Godot import the textures and audio on the first launch.
5. The main menu opens over the starter table. Click your green **begin!** image to enter the starter setup. Use File → New table for an empty table.

This build uses the Compatibility renderer rather than Forward+ to reduce hardware requirements. Meshes, room materials and interaction sounds are created for this project. The D6 faces and the Begin/Settings images are the artwork supplied by the user.

## Controls

| Input | Action |
|---|---|
| Left-click / drag | Select, lift and move an item |
| Release after moving quickly | Throw the item |
| Shift + click | Add or remove an item from the selection |
| Ctrl + A | Select all items |
| Middle mouse drag | Orbit camera |
| Shift + middle mouse drag | Pan camera |
| Mouse wheel | Zoom |
| Q / E | Rotate selected objects 45 degrees |
| F | Flip a card or rotate an object |
| R | Roll selected dice |
| L | Lock / unlock selection |
| T | Top-down camera |
| Delete | Delete selected objects |
| Ctrl + Z / Ctrl + Y | Undo / redo (host or offline) |
| Ctrl + S | Quick save |
| Right-click | Context menu |
| Esc | Clear selection |

Open categories in the **Objects** panel to add pieces by clicking a button or dragging it onto the table. Click a category heading again to collapse it. The **Selection → Actions** dropdown shows actions relevant to the selected items; Properties can be expanded or collapsed independently. The View menu can hide/show either side panel. Tools → Toggle snapping enables the half-unit grid on release. Tools → Ruler and Draw leave annotations on the table; choose Tools → Select to return to moving objects.

## Cards, bags and groups

- Spawn a deck for a 52-card playing-card deck. Right-click it or use Selection → Actions. **Draw to table** draws one publicly, **Draw to hand** draws one directly into your private player hand, and **Draw five to hand** draws up to five. Deal one or five to every connected seat. Shuffle or stack cards as before.
- Use To hand or drag an item into your seat's colored zone. Its content is hidden from other players in normal game views; Reveal moves it back into public play. The host is trusted and owns the full state.
- **Drag an unlocked item over a stationary bag and release it** to store it. Alternatively Shift-click a bag and one or more movable objects and choose Actions → Put selected items in bag. Right-click the bag or select Actions → Take out of bag to retrieve one item beside it. The bag displays its item count, stores full item records, and preserves those records through saves. Nested bags are not supported.
- Group stores a group ID; clicking one member selects its group. Stack places non-card pieces vertically. Ungroup removes the assignment.
- Seven convex physical dice are available: D4, D6, D8, D10, D12, D20 and D100. The D100 is an approximately spherical 100-face polyhedron, numbered 1–100. These simulated dice are not calibrated for statistical fairness. When a die settles, the host reports its value in chat. The D4 is read from the resting face.
- The D6 uses six mechanically cropped square textures from your paper net. The original adjacency is preserved. The assigned roll values are: bottom red character = 1, lower-center image = 2, right drawing = 3, left drawing = 4, upper drawing = 5, center green 6 = 6. The printed flaps and borders are not included.
- Counters have +/− controls. Pawn and miniature geometry is intentionally simple and can be replaced with self-contained imported GLB models.

## Custom assets and packages

In the Objects panel, import a PNG/JPG/WebP image as a card or board, or import a self-contained GLB model. Imported images are capped at 2048 pixels per side, and imports are limited to 2 MB per asset, 12 assets per table. Embedded GLB files use normalized dimensions and a simple box collision proxy.

File → Save as writes a portable `.ppbox` JSON package containing the objects, poses, decks, bags, groups, rule definitions, marks and imported asset bytes. Share that package to let another player use File → Open. The sample packages in `examples/` are ready-made token and card/dice setups (sandbox examples, without enforced board-game rules). The quick save and autosave are in Godot's user data folder. Autosave runs every 90 seconds by default.

The room uses one fixed table appearance. You can import your own board or model as an object; there is no separate room/table mesh designer.

## Multiplayer

- Choose **Session → Host**, enter a display name and UDP port (default 8910). The host uses Godot ENet and simulates physical items.
- Another player can use the LAN lobby list (UDP discovery on port 8911) or enter the host's address and port and choose Join. The limit is ten total connected people including the host.
- A host on another network needs suitable UDP forwarding and firewall configuration. There is no public internet matchmaking, relay, cloud account or NAT traversal.
- Each player gets a seat and color. Choose spectator to join without table-editing rights. Hosts can revoke guest editing, kick players, or free reserved seats.
- A local reconnect token allows reconnecting to a reserved seat while the same host session remains open. Disconnecting restores the local offline table that was open before joining.
- Chat is a plain-text panel. The host sends regular table snapshots and distributes imported assets; simulation is authoritative on the host. This early implementation uses snapshot updates instead of a polished interpolation/prediction layer.
- This is intended for trusted friends. The host has access to the complete game data; other users receive redacted card/deck/bag state. Custom imported asset bytes are distributed to clients. It has not had a production security or adversarial network review. Do not expose it directly to the public internet.

## Bounded custom rules

Select or spawn a Button. In Selection, set the label and enter one command per line in the **Rule commands** field, then apply properties and choose Run rule. This is a deliberately constrained command interpreter, not arbitrary GDScript execution.

Commands:

```text
roll
shuffle
draw
spawn d6
counter 7 1
message Round started
```

- roll/shuffle/draw act on eligible dice or decks.
- spawn accepts one built-in object type.
- counter takes an object ID and a change amount from -10 to 10.
- message adds a line to the session chat.
- Up to 12 lines and 500 characters per button. Lines starting with # are comments. No file, OS, web, or arbitrary script access.

## Exports

Windows and Linux export presets are included. Install the matching Godot export templates, make the target `builds/windows` and `builds/linux` directories, then use Project → Export. Export binaries have not been built or tested in this workspace.

## Development and validation

- `scripts/workshop.gd`: interaction, commands, history, persistence and annotations.
- `scripts/piece.gd`: meshes, colliders, card faces, dice and custom assets.
- `scripts/table_room.gd`: table, grid, lighting and seat zones.
- `scripts/orbit_camera.gd`: orbit/pan/zoom camera.
- `scripts/network.gd`: host-authoritative ENet, lobby discovery, roster, chat and permissions.
- `scripts/interface.gd`: ordinary menus, library, properties, context menu and dialogs.
- `tools/make_assets.py`: reproducible original assets (Python, NumPy, Pillow and SciPy needed only to regenerate).
- `tools/make_examples.py`: reproducible sample table packages.
- `tests/check_package.py`: static asset, structure and script-reference checks. Requires Python, NumPy and Pillow.
- `tests/smoke.gd`: Godot runtime regression tests covering artwork buttons, dropdowns, item behavior, geometry, drawing to hand, bags, undo/redo, actual gravity, picking and save/load.
- `tests/input_smoke.gd`: injects mouse events through the actual viewport input path, including a bag drag/drop, its right-click retrieval, and the drawing tools.
- `tests/network_smoke.gd`: tests two independent Godot game instances connected over localhost ENet, including bag and draw-to-hand propagation, chat, permissions and reconnection.
- `tests/feature_smoke.gd`: checks spawning, shuffle/deal/stack, flipping, snapping/throwing, the property editor, rule buttons, camera controls, board/model imports and a complete D100 roll.

Suggested validation on a machine with Godot:

```bash
godot --headless --path . --editor --import --quit
godot --headless --path . --script res://tests/smoke.gd
godot --headless --path . --script res://tests/input_smoke.gd
godot --headless --path . --script res://tests/network_smoke.gd
godot --headless --path . --script res://tests/feature_smoke.gd
```

The revised build was imported and tested with the official Godot 4.3 Linux editor. See `tests/last_run.txt` for the actual test results. A graphical desktop and Windows export were not tested in this workspace; the headless renderer may emit known dummy-mesh warnings even on successful tests. Test the final UI on your own desktop before distributing the project.

## Windows downloader and updates

Use `Tabletop-Poopbox.cmd` from the repository root or latest GitHub Release.
Double-click this small launcher to install the current version and check for
updates before every launch. The first run downloads the portable Godot 4.3
Windows x64 runtime (no editor installation or administrator access is required).
Installed versions live in your local app data, while Godot's `user://` saves,
settings, and autosaves stay in their normal separate folder. Updates are
verified and staged before use; if an update fails, the launcher can start the
most recent installed build. The launcher checks GitHub Releases first and
uses the repository's checksum-verified distribution only if no release exists.
Opening the project directly in the Godot editor bypasses the downloader.

## 0.3.0 interaction changes

- Local drag updates follow pointer motion without the online request throttle.
- Clicking, rather than moving, an item preserves its location, private-hand
  membership and undo history.
- Shift-click selects/deselects whole groups; selection skips other players'
  hidden pieces.
- The ruler displays a live measurement and the drawing tool previews strokes.
- Deck, bag, dice and counter actions appear before general editing actions.
- Tool menus show the active tool and snapping state.
- Multiplayer snapshots are sent at 10 Hz; small remote transforms are
  interpolated, while large relocations are applied directly.
- The five Godot test scripts cover 126 checks. See `tests/last_run.txt`.

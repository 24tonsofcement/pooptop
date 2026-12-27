# Tabletop Poopbox

An original Godot 4 tabletop sandbox.

## Play on Windows (64-bit)

Download [Tabletop-Poopbox.cmd](https://raw.githubusercontent.com/24tonsofcement/pooptop/main/Tabletop-Poopbox.cmd), then double-click it. Keep using that same file to launch the game: it checks for updates automatically. It installs the game and pinned portable Godot runtime into your local app data without administrator rights. Your saved tables and settings are kept separately.

For direct downloads, see [Releases](https://github.com/24tonsofcement/pooptop/releases). The Godot source project is in [Tabletop Poopbox](Tabletop%20Poopbox/README.md).

## Publishing a new version

1. Bump `application/config/version` in `Tabletop Poopbox/project.godot` to a new numeric version, e.g. `0.3.1`.
2. Run `python3 tools/package_release.py` from the repository root to regenerate the ZIP and its checksum manifest.
3. Commit the source, ZIP and manifest together on `main`. The release workflow publishes the matching version if workflow execution is enabled. Never replace the files of an already published version; bump the version instead.
4. If Actions is unavailable, create a release with a matching tag (e.g. `v0.3.1`) and attach `dist/Tabletop-Poopbox-project.zip` and `Tabletop-Poopbox.cmd`. The fallback distribution is usable before the first release is published.

Game source: Godot 4.3. Windows 64-bit launcher: Windows PowerShell 5.1 (built into Windows 10 and 11).

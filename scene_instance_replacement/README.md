# Level Scenes Instance Replacement


Replace selected nodes in the Scene outliner with instances of another scene. Similar to Unreal Engine’s “Replace Selected Actors with”.


**Author:** Te Zhang  
**Version:** 1.0


---


## Features


- **Replace multiple nodes at once** — Select several nodes in the Scene tree, then choose a replacement scene; all selected nodes are replaced in one action.
- **Two ways to pick a scene:**
  - **Use FileSystem Selection** — Use the first `.tscn` file currently selected in the FileSystem dock.
  - **Browse...** — Open a dialog to pick from a project tree, recent list, or by typing a path.
- **Copy Properties** (optional) — When enabled, copies name, groups, metadata, and transform (Node3D / Node2D / Control) from the original node to the new instance.
- **Undo support** — Replacements are registered with the editor undo system; you can undo (Ctrl+Z) to restore the original nodes.
- **Recent list** — The Browse dialog remembers the last few replaced scenes for quick reuse.
- **Filter** — In the Browse dialog, type to filter the scene tree; use the ✕ button to clear the filter.


---


## Requirements


- **Godot 4.4** (tested with Godot 4.4; may work on 4.0+).


---


## Installation


1. Copy the `scene_instance_replacement` folder into your project’s `addons/` directory:
   ```
   project/
   addons/
   scene_instance_replacement/
   ├── plugin.cfg
   ├── scene_instance_replacement.gd
   └── README.md
   ```
2. In Godot: **Project → Project Settings → Plugins**.
3. Find **Level Scenes Instance Replacement** and enable it.


---


## Usage


### Replace using FileSystem selection


1. In the **Scene** dock, select one or more nodes you want to replace (not the root).
2. In the **FileSystem** dock, select a `.tscn` file (the first selected scene is used).
3. Right‑click the selected node(s) in the Scene tree → **Replace Instances With...** → **Use FileSystem Selection**.
4. The selected nodes are replaced with instances of that scene. You can undo with Ctrl+Z.
5. Copy original properties.


If nothing is selected in the FileSystem or the selection is not a valid scene, an error message is shown in the Output panel.


---


### Replace using the Browse dialog


1. In the **Scene** dock, select one or more nodes you want to replace (not the root).
2. Right‑click the selected node(s) → **Replace Instances With...** → **Browse...**.
3. In the **Replace Instances With** dialog:
   - **Copy Properties** — Leave checked to keep name, groups, metadata, and transform; uncheck to use the new scene’s defaults.
   - **Recent** — Click a recent scene to select it, or double‑click to confirm.
   - **Path** — Type a full path (e.g. `res://scenes/foo.tscn`) and press Enter to select that scene.
   - **Filter** — Type to narrow the tree; the tree expands to show matches. Use **✕** to clear the filter.
   - **Tree** — Expand folders and click a `.tscn` item to select it.
4. Click **Replace** to perform the replacement, or **Cancel** / close the window to abort.


Replacements are undoable (Ctrl+Z).


---


## Copy Properties


When **Copy Properties** is enabled, the plugin copies from each original node to the new instance:


| Node type | Copied data |
|-----------|-------------|
| All      | Name, groups, metadata |
| Node3D   | `global_transform` |
| Node2D   | `global_position`, `global_rotation`, `global_scale` |
| Control  | `global_position`, `size` |


When disabled, the new instance keeps its scene defaults; the editor may still adjust position when reparenting.


---


## License


See the project root or repository for license information.

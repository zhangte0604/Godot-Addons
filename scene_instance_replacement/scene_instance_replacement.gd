@tool
extends EditorPlugin


## Replace Selected Scenes — Right-click selected nodes in Scene outliner, choose
## "Replace Instances With..." → Use FileSystem Selection (first .tscn in FileSystem) or Browse...
## Dialog: recent list, path bar, filter + clear, scene tree; Copy Properties; Replace (undoable).


const MAX_RECENT_PATHS := 8
const DIALOG_SIZE := Vector2i(480, 460)


var _context_menu_plugin: EditorContextMenuPlugin
var _pending_nodes: Array[Node] = []
var _replace_dialog: Window
var _copy_properties_check: CheckBox
var _filter_edit: LineEdit
var _path_edit: LineEdit
var _scene_tree: Tree
var _recent_list: ItemList
var _replace_btn: Button
var _all_scene_paths: PackedStringArray = []
var _recent_scene_paths: Array[String] = []
var _pending_recent_path: String = ""




## Register context menu for Scene tree outliner.
func _enter_tree() -> void:
	_context_menu_plugin = _ReplaceScenesContextMenu.new(self)
	add_context_menu_plugin(EditorContextMenuPlugin.CONTEXT_SLOT_SCENE_TREE, _context_menu_plugin)




## Unregister context menu and free dialog.
func _exit_tree() -> void:
	if _context_menu_plugin:
		remove_context_menu_plugin(_context_menu_plugin)
		_context_menu_plugin = null
	if _replace_dialog and is_instance_valid(_replace_dialog):
		_replace_dialog.queue_free()
		_replace_dialog = null




# Avoid spawning editor UI in headless/CI runs.
func _is_headless() -> bool:
	return DisplayServer.get_name() == "headless" or OS.has_feature("headless")




## Store nodes selected in Scene outliner; used as replacement targets.
func set_pending_nodes(nodes: Array) -> void:
	_pending_nodes.clear()
	for n in nodes:
		if n is Node and is_instance_valid(n):
			_pending_nodes.append(n)




## Replace pending nodes with first valid .tscn selected in FileSystem dock.
func replace_with_filesystem_selection() -> void:
	var paths: PackedStringArray = get_editor_interface().get_selected_paths()
	if paths.is_empty():
		push_error("Replace Selected Scenes: Nothing selected in the FileSystem dock. Select a .tscn file there, then use Replace Instances With → Use FileSystem Selection.")
		return
	for p in paths:
		if not p.ends_with(".tscn"):
			continue
		if not ResourceLoader.exists(p, "PackedScene"):
			push_error("Replace Selected Scenes: Selected file is not a valid scene: %s" % p)
			return
		replace_selected_with_scene(p, true)
		return
	push_error("Replace Selected Scenes: No .tscn file selected in the FileSystem dock. Select a scene file, then use Replace Instances With → Use FileSystem Selection.")




## Open replace dialog: gather paths, reset filter/path, show recent list, popup.
func open_replace_dialog() -> void:
	# Headless import should skip UI-driven workflows
	if _is_headless():
		return
	if _pending_nodes.is_empty():
		return
	if _replace_dialog == null or not is_instance_valid(_replace_dialog):
		_setup_replace_dialog()
	_pending_recent_path = ""
	_all_scene_paths = _gather_scene_paths()
	_copy_properties_check.button_pressed = true
	_filter_edit.text = ""
	_filter_edit.placeholder_text = "Filter scenes (.tscn)..."
	_path_edit.text = ""
	_refresh_scene_tree("")
	_refresh_recent_list()
	_replace_dialog.popup_centered(DIALOG_SIZE)
	_filter_edit.grab_focus()




## Create dialog UI once: Copy Properties, recent list, path bar, filter + clear, tree, Replace/Cancel.
func _setup_replace_dialog() -> void:
	if _replace_dialog != null and is_instance_valid(_replace_dialog):
		return
	_replace_dialog = Window.new()
	_replace_dialog.title = "Replace Instances With"
	_replace_dialog.unresizable = true
	_replace_dialog.size = DIALOG_SIZE
	_replace_dialog.close_requested.connect(_on_replace_dialog_close)
	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 8
	vbox.offset_top = 8
	vbox.offset_right = -8
	vbox.offset_bottom = -8
	_replace_dialog.add_child(vbox)


	_copy_properties_check = CheckBox.new()
	_copy_properties_check.text = "Copy Properties"
	_copy_properties_check.button_pressed = true
	_copy_properties_check.tooltip_text = "Preserve transform, name, groups, and metadata"
	vbox.add_child(_copy_properties_check)


	var recent_label := Label.new()
	recent_label.text = "Recent Replaced Scenes:"
	vbox.add_child(recent_label)
	_recent_list = ItemList.new()
	_recent_list.custom_minimum_size.y = 60
	_recent_list.select_mode = ItemList.SELECT_SINGLE
	_recent_list.item_selected.connect(_on_recent_item_selected)
	_recent_list.item_activated.connect(_on_recent_item_activated)
	vbox.add_child(_recent_list)


	var path_row := HBoxContainer.new()
	var path_label := Label.new()
	path_label.text = "Path: "
	path_row.add_child(path_label)
	_path_edit = LineEdit.new()
	_path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_path_edit.placeholder_text = "Enter full path (e.g. res://assets/scenes/foo.tscn)"
	_path_edit.text_submitted.connect(_on_path_submitted)
	path_row.add_child(_path_edit)
	vbox.add_child(path_row)


	var filter_row := HBoxContainer.new()
	var filter_label := Label.new()
	filter_label.text = "Filter: "
	filter_row.add_child(filter_label)
	_filter_edit = LineEdit.new()
	_filter_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_filter_edit.placeholder_text = "Filter scenes..."
	_filter_edit.text_changed.connect(_on_filter_changed)
	filter_row.add_child(_filter_edit)
	var filter_clear_btn := Button.new()
	filter_clear_btn.text = "✕"
	filter_clear_btn.tooltip_text = "Clear filter"
	filter_clear_btn.pressed.connect(_on_filter_clear_pressed)
	filter_row.add_child(filter_clear_btn)
	vbox.add_child(filter_row)


	_scene_tree = Tree.new()
	_scene_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scene_tree.hide_root = true
	_scene_tree.item_selected.connect(_on_tree_item_selected)
	vbox.add_child(_scene_tree)


	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	_replace_btn = Button.new()
	_replace_btn.text = "Replace"
	_replace_btn.disabled = true
	_replace_btn.pressed.connect(_on_replace_pressed)
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.pressed.connect(_on_replace_dialog_close)
	btn_row.add_child(_replace_btn)
	btn_row.add_child(cancel_btn)
	vbox.add_child(btn_row)


	get_editor_interface().get_base_control().add_child(_replace_dialog)




## Return all .tscn paths under res:// (recursive, skips dot-names).
func _gather_scene_paths() -> PackedStringArray:
	var out: PackedStringArray = []
	var dir := DirAccess.open("res://")
	if dir == null:
		return out
	_gather_scene_paths_recursive(dir, "res://", out)
	return out




## Append .tscn paths under [param base] to [param out]; recurse into subdirs.
func _gather_scene_paths_recursive(dir: DirAccess, base: String, out: PackedStringArray) -> void:
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var path := base.path_join(name)
		if dir.current_is_dir():
			var sub := DirAccess.open(path)
			if sub:
				_gather_scene_paths_recursive(sub, path, out)
		elif name.ends_with(".tscn"):
			out.append(path)
		name = dir.get_next()
	dir.list_dir_end()




## Refill recent list from _recent_scene_paths; only adds paths that still load as PackedScene.
func _refresh_recent_list() -> void:
	_recent_list.clear()
	for path in _recent_scene_paths:
		if ResourceLoader.exists(path, "PackedScene"):
			_recent_list.add_item(path.get_file(), null, true)
			_recent_list.set_item_metadata(_recent_list.item_count - 1, path)
			_recent_list.set_item_tooltip(_recent_list.item_count - 1, path)




## On path LineEdit submit: normalize path, validate, select in tree, enable Replace.
func _on_path_submitted(text: String) -> void:
	var path := text.strip_edges()
	if path.is_empty():
		return
	if not path.begins_with("res://"):
		path = "res://" + path
	if not path.ends_with(".tscn"):
		path = path + ".tscn"
	if ResourceLoader.exists(path, "PackedScene"):
		_pending_recent_path = path
		_recent_list.deselect_all()
		_path_edit.text = path
		_replace_btn.disabled = false
		if not _path_matches_filter(path, _filter_edit.text):
			_filter_edit.text = ""
			_refresh_scene_tree("")
		_select_tree_item_by_path(path)




## On recent list single-click: set path, deselect tree, enable/disable Replace.
func _on_recent_item_selected(index: int) -> void:
	_scene_tree.deselect_all()
	var path: Variant = _recent_list.get_item_metadata(index)
	if path is String and path:
		_pending_recent_path = path
		_path_edit.text = path
		_replace_btn.disabled = false
	else:
		_pending_recent_path = ""
		_path_edit.text = ""
		_replace_btn.disabled = true




## On recent list double-click: select that path then run Replace (confirm and close).
func _on_recent_item_activated(index: int) -> void:
	_on_recent_item_selected(index)
	if not _get_chosen_scene_path().is_empty():
		_on_replace_pressed()




## Push path to front of recent list; keep list size <= MAX_RECENT_PATHS.
func _add_to_recent(path: String) -> void:
	if path.is_empty():
		return
	_recent_scene_paths.erase(path)
	_recent_scene_paths.insert(0, path)
	if _recent_scene_paths.size() > MAX_RECENT_PATHS:
		_recent_scene_paths.resize(MAX_RECENT_PATHS)




## True if path or its filename contains [param filter] (case-insensitive).
func _path_matches_filter(path: String, filter: String) -> bool:
	if filter.is_empty():
		return true
	var lower := filter.to_lower()
	return path.to_lower().contains(lower) or path.get_file().to_lower().contains(lower)




## Expand parents of item with [param path], select it, scroll into view.
func _select_tree_item_by_path(path: String) -> void:
	var root: TreeItem = _scene_tree.get_root()
	if root == null:
		return
	var found := _find_tree_item_with_path(root, path)
	if found != null:
		var parent := found.get_parent()
		while parent != null:
			parent.collapsed = false
			parent = parent.get_parent()
		found.select(0)
		_scene_tree.scroll_to_item(found)




## Recursively find TreeItem whose metadata(0) equals [param path]; null if none.
func _find_tree_item_with_path(item: TreeItem, path: String) -> TreeItem:
	var meta: Variant = item.get_metadata(0)
	if meta is String and meta == path:
		return item
	var child: TreeItem = item.get_first_child()
	while child != null:
		var result := _find_tree_item_with_path(child, path)
		if result != null:
			return result
		child = child.get_next()
	return null




## Rebuild scene tree using current filter text.
func _on_filter_changed(new_text: String) -> void:
	_refresh_scene_tree(new_text)




## Clear filter line and rebuild full tree.
func _on_filter_clear_pressed() -> void:
	_filter_edit.text = ""
	_refresh_scene_tree("")




## Rebuild tree from _all_scene_paths; when filtering, restrict paths and expand all folders.
func _refresh_scene_tree(filter: String) -> void:
	_scene_tree.clear()
	var paths := _all_scene_paths
	var expand_all: bool = false
	if not filter.is_empty():
		var lower := filter.to_lower()
		paths = PackedStringArray()
		for p in _all_scene_paths:
			var pl := p.to_lower()
			if pl.contains(lower) or p.get_file().to_lower().contains(lower):
				paths.append(p)
		expand_all = true
	var structure := _build_tree_structure(paths)
	var root := _scene_tree.create_item()
	_populate_tree_recursive(_scene_tree, root, structure, "res://", expand_all)
	_replace_btn.disabled = true




## Build nested dict: segment -> subdict for folders, or string for .tscn path.
func _build_tree_structure(paths: PackedStringArray) -> Dictionary:
	var root: Dictionary = {}
	for path in paths:
		var parts := path.split("/")
		if parts.size() < 2:
			continue
		# parts[0] is "res:", parts[1..] are segments
		var current: Variant = root
		for i in range(1, parts.size()):
			var seg: String = parts[i]
			if seg.is_empty():
				continue
			var is_file: bool = seg.ends_with(".tscn")
			if is_file:
				if current is Dictionary:
					current[seg] = path
				break
			else:
				if current is Dictionary:
					if not current.has(seg):
						current[seg] = {}
					current = current[seg]
				else:
					break
	return root




## Create TreeItems from [param node] (dict); folders collapsed unless [param expand_all].
func _populate_tree_recursive(tree: Tree, parent_item: TreeItem, node: Variant, path_so_far: String, expand_all: bool) -> void:
	if node is String:
		return
	var dict: Dictionary = node as Dictionary
	var keys: Array = dict.keys()
	keys.sort()
	for key in keys:
		var val: Variant = dict[key]
		var item := tree.create_item(parent_item)
		item.set_text(0, key)
		var full_path: String = path_so_far.path_join(key)
		if val is String:
			item.set_metadata(0, val)
		else:
			item.collapsed = not expand_all
			_populate_tree_recursive(tree, item, val, full_path, expand_all)




## Sync path bar and Replace button from selected tree item (only .tscn enables Replace).
func _on_tree_item_selected() -> void:
	var selected: TreeItem = _scene_tree.get_selected()
	if selected == null:
		_replace_btn.disabled = _pending_recent_path.is_empty()
		_path_edit.text = _pending_recent_path
		return
	_pending_recent_path = ""
	_recent_list.deselect_all()
	var path: Variant = selected.get_metadata(0)
	if path is String:
		_path_edit.text = path
	var is_scene: bool = path is String and (path as String).ends_with(".tscn")
	_replace_btn.disabled = not is_scene




## Run replacement with chosen path and copy-properties option; add to recent, close dialog.
func _on_replace_pressed() -> void:
	var path: String = _get_chosen_scene_path()
	if path.is_empty():
		return
	var copy_properties: bool = _copy_properties_check.button_pressed
	_on_replace_dialog_close()
	replace_selected_with_scene(path, copy_properties)
	_add_to_recent(path)




## Return currently chosen scene path: recent list selection or selected tree item (.tscn only).
func _get_chosen_scene_path() -> String:
	if not _pending_recent_path.is_empty():
		return _pending_recent_path
	var selected: TreeItem = _scene_tree.get_selected()
	if selected == null:
		return ""
	var p: Variant = selected.get_metadata(0)
	if p is String and (p as String).ends_with(".tscn"):
		return p
	return ""




## Free replace dialog window (Replace, Cancel, or X).
func _on_replace_dialog_close() -> void:
	if _replace_dialog != null and is_instance_valid(_replace_dialog):
		_replace_dialog.queue_free()
		_replace_dialog = null




## Replace _pending_nodes with instances of [param scene_path]; undoable; optional copy of name/transform/groups/metadata.
func replace_selected_with_scene(scene_path: String, copy_properties: bool) -> void:
	if _pending_nodes.is_empty():
		return
	if not ResourceLoader.exists(scene_path, "PackedScene"):
		push_error("Replace Selected Scenes: Not a scene resource: %s" % scene_path)
		return
	var packed: PackedScene = load(scene_path) as PackedScene
	if not packed:
		push_error("Replace Selected Scenes: Failed to load scene: %s" % scene_path)
		return


	var edited_root: Node = get_editor_interface().get_edited_scene_root()
	if not edited_root:
		return


	# Process in reverse order so indices don't shift when we remove nodes
	var to_process: Array[Dictionary] = []
	for node in _pending_nodes:
		if not is_instance_valid(node) or node.get_parent() == null:
			continue
		if node == edited_root:
			continue
		var parent: Node = node.get_parent()
		var index: int = node.get_index()
		var copy_data: Dictionary = _capture_node_properties(node)
		to_process.append({"node": node, "parent": parent, "index": index, "copy_data": copy_data})


	# Sort by parent then index descending so sibling order is preserved when replacing
	to_process.sort_custom(func(a, b):
		if a.parent != b.parent:
			return a.parent.get_instance_id() < b.parent.get_instance_id()
		return a.index > b.index
	)


	# Create new nodes and register undo so replacement can be undone
	for item in to_process:
		var new_node: Node = packed.instantiate()
		if not new_node:
			continue
		if copy_properties:
			_apply_node_properties(item.copy_data, new_node)
		item["new_node"] = new_node


	var undo: EditorUndoRedoManager = get_undo_redo()
	undo.create_action("Replace with Scene")


	for item in to_process:
		if not item.has("new_node"):
			continue
		var old_node: Node = item.node
		var new_node: Node = item.new_node
		var parent: Node = item.parent
		var index: int = item.index
		undo.add_do_method(self, "_replace_do", parent, index, old_node, new_node, edited_root)
		undo.add_undo_method(self, "_replace_undo", parent, index, old_node, new_node, edited_root)
		undo.add_do_reference(new_node)


	undo.commit_action()
	_pending_nodes.clear()




## Undo/redo do: remove old node, add new at index, set owner.
func _replace_do(parent: Node, index: int, old_node: Node, new_node: Node, edited_root: Node) -> void:
	parent.remove_child(old_node)
	parent.add_child(new_node)
	parent.move_child(new_node, index)
	new_node.owner = edited_root




## Undo/redo undo: remove new node, restore old at index, set owner.
func _replace_undo(parent: Node, index: int, old_node: Node, new_node: Node, edited_root: Node) -> void:
	parent.remove_child(new_node)
	parent.add_child(old_node)
	parent.move_child(old_node, index)
	old_node.owner = edited_root




## Capture name, groups, metadata, and transform from node while still in tree (Node3D/Node2D/Control).
func _capture_node_properties(node: Node) -> Dictionary:
	var data: Dictionary = {
		"name": node.name,
		"groups": [],
		"metadata": {}
	}
	for group_name in node.get_groups():
		data.groups.append(group_name)
	for key in node.get_meta_list():
		data.metadata[key] = node.get_meta(key)
	if node is Node3D:
		data["global_transform"] = (node as Node3D).global_transform
	elif node is Node2D:
		var n: Node2D = node as Node2D
		data["global_position_2d"] = n.global_position
		data["global_rotation_2d"] = n.global_rotation
		data["global_scale_2d"] = n.global_scale
	elif node is Control:
		var c: Control = node as Control
		data["global_position_control"] = c.global_position
		data["size"] = c.size
	return data




## Apply captured properties to new node (Node3D, Node2D, or Control as appropriate).
func _apply_node_properties(data: Dictionary, to: Node) -> void:
	to.name = data.get("name", to.name)
	for group_name in data.get("groups", []):
		to.add_to_group(group_name)
	for key in data.get("metadata", {}):
		to.set_meta(key, data.metadata[key])
	if data.has("global_transform") and to is Node3D:
		(to as Node3D).global_transform = data.global_transform
	elif data.has("global_position_2d") and to is Node2D:
		var t2: Node2D = to as Node2D
		t2.global_position = data.global_position_2d
		t2.global_rotation = data.global_rotation_2d
		t2.global_scale = data.global_scale_2d
	elif data.has("global_position_control") and to is Control:
		var tc: Control = to as Control
		tc.global_position = data.global_position_control
		tc.size = data.size




## Context menu for Scene tree: adds "Replace Instances With..." with Use FileSystem Selection | Browse...
class _ReplaceScenesContextMenu extends EditorContextMenuPlugin:
	const ID_SELECTED_SCENE := 0
	const ID_BROWSE := 1


	var _main_plugin: EditorPlugin


	func _init(main_plugin: EditorPlugin) -> void:
		_main_plugin = main_plugin


	## Build submenu when Scene outliner context menu opens; only if valid nodes selected.
	func _popup_menu(paths: PackedStringArray) -> void:
		var selection = EditorInterface.get_selection()
		if not selection:
			return
		var selected_nodes: Array = selection.get_selected_nodes()
		if selected_nodes.is_empty():
			return
		var edited_root = EditorInterface.get_edited_scene_root()
		if not edited_root:
			return
		var nodes: Array[Node] = []
		for n in selected_nodes:
			if n is Node and is_instance_valid(n) and n != edited_root and n.get_parent() != null:
				nodes.append(n)
		if nodes.is_empty():
			return
		_main_plugin.set_pending_nodes(nodes)
		var submenu := PopupMenu.new()
		submenu.add_item("Use FileSystem Selection", ID_SELECTED_SCENE)
		submenu.add_item("Browse...", ID_BROWSE)
		submenu.id_pressed.connect(_on_submenu_id_pressed)
		add_context_submenu_item("Replace Instances With...", submenu)


	## Handle submenu choice: Use FileSystem Selection or Browse...
	func _on_submenu_id_pressed(id: int) -> void:
		if id == ID_SELECTED_SCENE:
			_main_plugin.replace_with_filesystem_selection()
		elif id == ID_BROWSE:
			_main_plugin.open_replace_dialog()

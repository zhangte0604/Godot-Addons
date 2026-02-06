@tool
extends EditorScenePostImport

## Mesh Importer - A post-import processor for Static and Skinned Mesh Processing
##
## Automatically extracts meshes, materials, skeletons, and animations from imported files.
## Generates mesh resources and scene files to their appropriate directories with naming conventions.
## Supports both static meshes (SM_) and skinned meshes (SKM_).
## The imported scene will be deleted after processing.
##
## Usage: Attach this script to Project Settings > Import Defaults > Importer: Scene > Import Script Path
## Called automatically after a file is imported. Currently supports FBX and GLB formats.

# =============================================================================
# CONSTANTS AND CONFIGURATION
# =============================================================================

# Configuration loaded from JSON file
var _config: Dictionary = {}
var _config_loaded: bool = false

# Cache for frequently used resources
var _cached_shader: Shader = null
var _cached_shader_path: String = ""

func _is_headless_import() -> bool:
	# Avoid spawning editor UI in headless/CI runs.
	return DisplayServer.get_name() == "headless" or OS.has_feature("headless")

func _load_configuration() -> void:
	"""Load configuration from JSON file (cached)"""
	if _config_loaded:
		return

	var config_path = "res://addons/mesh_importer/config.json"

	# Validate config file exists
	if not FileAccess.file_exists(config_path):
		call_deferred("_show_config_missing_error", config_path)
		_config_loaded = true
		return

	var file = FileAccess.open(config_path, FileAccess.READ)
	if file == null:
		call_deferred("_show_config_missing_error", config_path)
		_config_loaded = true
		return

	var json_string = file.get_as_text()
	file.close()

	# Validate JSON content
	if json_string.is_empty():
		call_deferred("_show_config_parse_error", config_path, "Configuration file is empty")
		_config_loaded = true
		return

	var json = JSON.new()
	var parse_result = json.parse(json_string)

	if parse_result != OK:
		call_deferred("_show_config_parse_error", config_path, json.get_error_message())
		_config_loaded = true
		return

	# Validate required configuration structure
	if not _validate_config_structure(json.data):
		call_deferred("_show_config_parse_error", config_path, "Invalid configuration structure")
		_config_loaded = true
		return

	_config = json.data
	_config_loaded = true

func _validate_config_structure(config: Dictionary) -> bool:
	"""Validate that the configuration has the required structure"""
	var required_sections = ["naming", "shader", "textures", "attributes", "directories", "import"]

	for section in required_sections:
		if not config.has(section):
			push_error("🔧 MESH IMPORTER - Configuration missing required section: " + section)
			return false

	# Validate naming section
	if not config.naming.has("valid_prefixes") or not config.naming.has("mesh_prefixes"):
		push_error("🔧 MESH IMPORTER - Configuration naming section missing required fields")
		return false

	# Validate shader section
	if not config.shader.has("standard_shader_name"):
		push_error("🔧 MESH IMPORTER - Configuration shader section missing standard_shader_name")
		return false

	# Validate textures section
	if not config.textures.has("valid_formats") or not config.textures.has("patterns") or not config.textures.has("prefix"):
		push_error("🔧 MESH IMPORTER - Configuration textures section missing required fields")
		return false

	# Validate attributes section
	if not config.attributes.has("valid_types"):
		push_error("🔧 MESH IMPORTER - Configuration attributes section missing valid_types")
		return false

	# Validate directories section
	var required_dirs = ["mesh", "materials", "textures", "animation", "skeleton", "animation_library"]
	for dir_name in required_dirs:
		if not config.directories.has(dir_name):
			push_error("🔧 MESH IMPORTER - Configuration directories section missing: " + dir_name)
			return false

	# Validate import section
	if not config.import.has("supported_format"):
		push_error("🔧 MESH IMPORTER - Configuration import section missing supported_format")
		return false

	return true

func _show_config_missing_error(config_path: String) -> void:
	"""Show error message when config.json file is missing"""
	push_error("🔧 MESH IMPORTER - Configuration File Missing: " + config_path)
	push_error("🔧 MESH IMPORTER - Please create the config.json file in the mesh_importer addon directory with the required configuration settings.")

func _show_config_parse_error(config_path: String, error_message: String) -> void:
	"""Show error message when config.json file fails to parse"""
	push_error("🔧 MESH IMPORTER - Configuration Parse Error in " + config_path + ": " + error_message)
	push_error("🔧 MESH IMPORTER - Please check the JSON syntax in your config.json file and fix any errors.")

# Configuration getter functions - use config data directly, no fallbacks
func _get_valid_prefixes() -> Array:
	if not _config.has("naming") or not _config.naming.has("valid_prefixes"):
		push_error("🔧 MESH IMPORTER - Configuration missing valid_prefixes in naming section - stopping import")
		return []
	return _config.naming.valid_prefixes

func _get_standard_shader_name() -> String:
	if not _config.has("shader") or not _config.shader.has("standard_shader_name"):
		push_error("🔧 MESH IMPORTER - Configuration missing standard_shader_name in shader section - stopping import")
		return ""
	return _config.shader.standard_shader_name

func _get_valid_texture_formats() -> Array:
	if not _config.has("textures") or not _config.textures.has("valid_formats"):
		push_error("🔧 MESH IMPORTER - Configuration missing valid_formats in textures section - stopping import")
		return []
	return _config.textures.valid_formats

func _get_valid_attribute_types() -> Array:
	if not _config.has("attributes") or not _config.attributes.has("valid_types"):
		push_error("🔧 MESH IMPORTER - Configuration missing valid_types in attributes section - stopping import")
		return []
	return _config.attributes.valid_types

func _get_texture_patterns() -> Dictionary:
	if not _config.has("textures") or not _config.textures.has("patterns"):
		push_error("🔧 MESH IMPORTER - Configuration missing patterns in textures section - stopping import")
		return {}
	return _config.textures.patterns

func _get_texture_prefix() -> String:
	if not _config.has("textures") or not _config.textures.has("prefix"):
		push_error("🔧 MESH IMPORTER - Configuration missing prefix in textures section - stopping import")
		return ""
	return _config.textures.prefix

func _get_mesh_prefix(mesh_type: String) -> String:
	if not _config.has("naming") or not _config.naming.has("mesh_prefixes"):
		push_error("🔧 MESH IMPORTER - Configuration missing mesh_prefixes in naming section - stopping import")
		return ""

	if not _config.naming.mesh_prefixes.has(mesh_type):
		push_error("🔧 MESH IMPORTER - Configuration missing mesh prefix for type: " + mesh_type + " in mesh_prefixes - stopping import")
		return ""

	return _config.naming.mesh_prefixes[mesh_type]

func _get_material_prefix() -> String:
	if not _config.has("naming") or not _config.naming.has("material_prefix"):
		push_error("🔧 MESH IMPORTER - Configuration missing material_prefix in naming section - stopping import")
		return ""
	return _config.naming.material_prefix

func _get_skeleton_prefix() -> String:
	if not _config.has("naming") or not _config.naming.has("skeleton_prefix"):
		push_error("🔧 MESH IMPORTER - Configuration missing skeleton_prefix in naming section - stopping import")
		return ""
	return _config.naming.skeleton_prefix

func _get_animation_library_prefix() -> String:
	if not _config.has("naming") or not _config.naming.has("animation_library_prefix"):
		push_error("🔧 MESH IMPORTER - Configuration missing animation_library_prefix in naming section - stopping import")
		return ""
	return _config.naming.animation_library_prefix

func _get_animation_library_suffix() -> String:
	if not _config.has("naming") or not _config.naming.has("animation_library_suffix"):
		push_error("🔧 MESH IMPORTER - Configuration missing animation_library_suffix in naming section - stopping import")
		return ""
	return _config.naming.animation_library_suffix

func _get_directory_name(dir_type: String) -> String:
	if not _config.has("directories") or not _config.directories.has(dir_type):
		push_error("🔧 MESH IMPORTER - Configuration missing directory name for type: " + dir_type + " in directories section - stopping import")
		return ""
	return _config.directories[dir_type]

func _get_supported_format() -> Array:
	if not _config.has("import") or not _config.import.has("supported_format"):
		push_error("🔧 MESH IMPORTER - Configuration missing supported_format in import section - stopping import")
		return []
	return _config.import.supported_format

func _get_file_extension(file_path: String) -> String:
	"""Get file extension from file path"""
	return file_path.get_extension().to_lower()


# =============================================================================
# MAIN ENTRY POINT
# =============================================================================

## @param scene Node - The imported root scene node
## @return Node - The original scene, unmodified
func _post_import(scene: Node) -> Node:
	if _is_headless_import():
		# Headless import should skip UI-driven workflows and leave the scene as-is.
		return scene if scene != null else Node3D.new()

	# Load configuration first
	_load_configuration()

	# Check if configuration loaded successfully
	if not _config_loaded or _config.is_empty():
		push_error("🔧 MESH IMPORTER - Configuration failed to load, skipping import")
		return scene if scene != null else Node3D.new()

	var source_file = get_source_file()

	# Check if file format is supported
	var extension = _get_file_extension(source_file)
	var supported_formats = _get_supported_format()
	if not supported_formats.has(extension):
		call_deferred("_show_unsupported_format_error", source_file)
		return scene if scene != null else Node3D.new()

	var validation_result = _validate_filename(source_file)

	if validation_result.error != OK:
		call_deferred("_show_validation_error", source_file)
		return scene if scene != null else Node3D.new()

	# Process based on mesh type
	var scene_data = _process_mesh_by_type(scene, source_file, validation_result)
	if scene_data.is_empty():
		return scene if scene != null else Node3D.new()

	# Check if file only contains animations without meshes for skinned mesh
	if validation_result.prefix == "SKM":
		var has_animations = _has_animations(scene)
		var has_meshes = _has_meshes(scene)
		scene_data["is_animation_only_file"] = has_animations and not has_meshes

	# Collect for batch import
	_collect_for_batch_import(scene_data)

	return scene if scene != null else Node3D.new()

# =============================================================================
# SHARED UTILITY FUNCTIONS
# =============================================================================

func _process_mesh_by_type(scene: Node, source_file: String, validation_result: Dictionary) -> Dictionary:
	"""Process import based on mesh type with content validation"""
	var detected_content_type = _detect_mesh_content_type(scene)

	# Auto-detect prefix if not provided
	var final_prefix = validation_result.prefix
	if final_prefix.is_empty():
		final_prefix = "SKM" if detected_content_type == "skinned" else "SM"
		validation_result.prefix = final_prefix

	if final_prefix == "SKM":
		if detected_content_type != "skinned":
			call_deferred("_show_content_mismatch_error", source_file, "SKM", detected_content_type)
			return {}
		return _process_skinned_mesh(scene, source_file, validation_result)
	elif final_prefix == "SM":
		if detected_content_type != "static":
			call_deferred("_show_content_mismatch_error", source_file, "SM", detected_content_type)
			return {}
		return _process_static_mesh(scene, source_file, validation_result)

	return {}

func _validate_filename(file_path: String) -> Dictionary:
	"""
    Validates the filename format. Prefixes are optional - auto-detected from content.
    Args:
        path (String): Full path to the asset.
    Returns:
        Dictionary with keys:
			- "error": Error code (OK or ERR_FILE_UNRECOGNIZED)
			- "path": Original file path
			- "name": Asset filename without extension
			- "prefix": Auto-detected or existing prefix (e.g. "SM", "SKM")
	"""
	var filename = file_path.get_file().get_basename()
	var parts = filename.split("_")

	# Check if filename has a valid prefix
	if parts.size() >= 2 and not parts[1].strip_edges().is_empty():
		var prefix = parts[0].to_upper()
		if prefix in _get_valid_prefixes():
			# Has valid prefix, use it
			return {"error": OK, "path": file_path, "name": filename, "prefix": prefix}

	# No valid prefix found, will be auto-detected later
	return {"error": OK, "path": file_path, "name": filename, "prefix": ""}

func _get_base_name(filename: String) -> String:
	"""Extract base name from filename by removing any valid prefix (case-insensitive)"""
	for prefix in _get_valid_prefixes():
		var prefix_with_underscore = prefix + "_"
		var prefix_lower = prefix.to_lower() + "_"

		# Check both uppercase and lowercase versions
		if filename.begins_with(prefix_with_underscore):
			return filename.replace(prefix_with_underscore, "")
		elif filename.begins_with(prefix_lower):
			return filename.replace(prefix_lower, "")
	return filename

func _get_material_name(mesh_info: Dictionary) -> String:
	"""Get material name from mesh surface0 material name"""
	var material_prefix = _get_material_prefix()
	var material = mesh_info.get("material")
	var base_name = mesh_info["name"]

	if material != null:
		var source_material_name = material.resource_name
		if not source_material_name.is_empty():
			base_name = source_material_name
		elif not material.get_class().is_empty():
			base_name = material.get_class()

	# Check if base_name already has the prefix to avoid double prefix
	if base_name.begins_with(material_prefix):
		return base_name
	else:
		return material_prefix + base_name

func _get_scene_name(file_path: String, base_name: String) -> String:
	"""Get scene name according to the file path and base name"""
	var path_parts = file_path.split("/")

	if path_parts.size() >= 3:
		# Get the last 3 parts: root folder, folder name, and file name
		var root_folder = path_parts[-3]  # e.g., "House"
		var folder_name = path_parts[-2]  # e.g., "RedHouse"
		return root_folder + "_" + folder_name + "_" + base_name + ".tscn"
	else:
		return base_name + ".tscn"

func _create_directories(base_path: String, dir_names: Array) -> void:
	"""Create directories if they don't exist"""
	for dir_name in dir_names:
		var dir_path = base_path + "/" + dir_name
		if not DirAccess.dir_exists_absolute(dir_path):
			var dir_access = DirAccess.open(base_path)
			if dir_access != null:
				var result = dir_access.make_dir_recursive(dir_name)
				if result != OK:
					push_warning("🔧 MESH IMPORTER - Failed to create directory: " + dir_name)

func _find_mesh_instances(node: Node) -> Array:
	"""Find all mesh instances in the imported file recursively"""
	var mesh_instances = []

	if node is MeshInstance3D:
		mesh_instances.append(node)

	for child in node.get_children():
		mesh_instances.append_array(_find_mesh_instances(child))

	return mesh_instances

func _find_nodes_of_type(node, type_name: String) -> Array:
	"""Find all nodes of a given type in the imported file"""
	var result = []

	if node == null or not is_instance_valid(node):
		return result

	if node.get_class() == type_name:
		result.append(node)

	if node.has_method("get_children"):
		for child in node.get_children():
			result.append_array(_find_nodes_of_type(child, type_name))

	return result

func _extract_nodes_with_children(scene: Node, node_type: String, include_children: bool = true) -> Array:
	"""Generic function to extract nodes of a specific type and optionally their children"""
	var target_nodes = _find_nodes_of_type(scene, node_type)
	var extracted_nodes = []

	for node in target_nodes:
		if node == null or not is_instance_valid(node):
			continue

		var node_duplicate = node.duplicate()

		# Store the original data
		var node_data = {
			"name": node.name,
			"transform": node.transform,
			"node": node_duplicate,
			"class": node.get_class(),
			"children": []
		}

		# Extract children if requested
		if include_children:
			for child in node.get_children():
				if child != null and is_instance_valid(child):
					var child_duplicate = child.duplicate()
					node_data.children.append({
						"name": child.name,
						"transform": child.transform,
						"node": child_duplicate,
						"class": child.get_class()
					})

		extracted_nodes.append(node_data)

	return extracted_nodes

func _extract_staticbody3d_data(scene: Node) -> Array:
	"""Extract StaticBody3D nodes and their children from the imported scene"""
	return _extract_nodes_with_children(scene, "StaticBody3D", true)

func _add_extracted_nodes_to_scene(root_node: Node, extracted_nodes: Array) -> void:
	"""Generic function to add extracted nodes and their children to a scene"""
	for node_data in extracted_nodes:
		var node = node_data["node"]
		node.name = node_data["name"]
		node.transform = node_data["transform"]

		root_node.add_child(node)
		node.owner = root_node

		# Add children of the node
		for child_data in node_data["children"]:
			var child_node = child_data["node"]
			child_node.name = child_data["name"]
			child_node.transform = child_data["transform"]

			node.add_child(child_node)
			child_node.owner = root_node

func _detect_mesh_content_type(scene: Node) -> String:
	"""Detect if the scene contains skinned or static mesh content by looking for skeleton"""
	var skeletons = _find_nodes_of_type(scene, "Skeleton3D")

	# If skeleton found, it's a skinned mesh; otherwise, it's static
	return "skinned" if skeletons.size() > 0 else "static"

func _has_animations(scene: Node) -> bool:
	"""Check if the scene contains any animations"""
	var animation_players = _find_nodes_of_type(scene, "AnimationPlayer")

	for player in animation_players:
		var anim_lib = player.get_animation_library("")
		if anim_lib != null and anim_lib.get_animation_list().size() > 0:
			return true

	return false

func _has_meshes(scene: Node) -> bool:
	"""Check if the scene contains any mesh instances"""
	var mesh_instances = _find_mesh_instances(scene)
	return mesh_instances.size() > 0

func _extract_source_path(file_path: String) -> String:
	"""Read the imported file as text to parse the source path as metadata"""
	# TODO: Check if other formats include the source path, handle binary formats, use Mudstack relative path

	if not FileAccess.file_exists(file_path):
		return ""

	var file = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return ""

	var content = file.get_as_text()
	file.close()

	if content.is_empty():
		return ""

	# Look for the Original|ApplicationNativeFile line in the imported file (FBX format)
	var lines = content.split("\n")
	for line in lines:
		if "Original|ApplicationNativeFile" in line:
			# Extract the path from the line
			# Format: P: "Original|ApplicationNativeFile", "KString", "", "", "C:\Users\Zhang Te\Desktop\cube.ma"
			var parts = line.split(",")
			if parts.size() >= 5:
				return parts[4].replace('"', "").strip_edges()  # The path is the 5th quoted string

	return ""

func _extract_mesh_attributes(file_path: String) -> Array:
	"""Read the imported file as text to parse the attributes as metadata"""
	# Works for Maya exported ASCII FBX files and other text-based formats
	# TODO: Handle other formats

	var mesh_attributes = []

	if not FileAccess.file_exists(file_path):
		return mesh_attributes

	var file = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return mesh_attributes

	var content = file.get_as_text()
	file.close()

	if content.is_empty():
		return mesh_attributes

	var lines = content.split("\n")
	var in_model_section = false
	var current_attributes = {}
	var brace_count = 0
	var valid_attr_types = _get_valid_attribute_types()

	for line in lines:
		# Look for Model sections that contain mesh attributes
		if "Model:" in line and "Mesh" in line:
			in_model_section = true
			current_attributes = {}
			brace_count = 0
			continue

		# If in a model section, look for the specific attributes
		if in_model_section:
			# Count braces to track when we're done with this model
			for character in line:
				if character == "{":
					brace_count += 1
				elif character == "}":
					brace_count -= 1

			# Only process if we have valid attribute types
			if valid_attr_types.size() > 0:
				for attr_type in valid_attr_types:
					var attr_pattern = 'P: "' + attr_type + '"'
					if attr_pattern in line:
						# Special case for Color attribute - only match KString type
						if attr_type == "Color" and "KString" not in line:
							continue

						var parts = line.split(",")
						if parts.size() >= 5:
							var attr_value = parts[4].replace('"', "").strip_edges()
							current_attributes[attr_type] = attr_value
						break

			# Check if we've reached the end of this model section
			if brace_count <= 0 and "}" in line:
				if current_attributes.size() > 0:
					mesh_attributes.append(current_attributes)
				in_model_section = false
				current_attributes = {}
				brace_count = 0

	return mesh_attributes

func _get_cached_shader() -> Shader:
	"""Get cached shader or find and cache it"""
	if _cached_shader != null:
		return _cached_shader

	var shader_path = _find_standard_shader()
	if not shader_path.is_empty():
		_cached_shader = load(shader_path)
		_cached_shader_path = shader_path

		if _cached_shader == null:
			push_warning("🔧 MESH IMPORTER - Failed to load shader from path: " + shader_path)

	return _cached_shader

func _create_material(material_path: String, textures_dir: String) -> void:
	"""Create a new ShaderMaterial with cached shader"""
	var material: ShaderMaterial = ShaderMaterial.new()

	var shader = _get_cached_shader()
	if shader != null:
		material.shader = shader

	_load_textures_for_material(material, textures_dir)

	var error = ResourceSaver.save(material, material_path)
	if error == Error.OK:
		_update_resource_cache(material_path)
	else:
		push_error("🔧 MESH IMPORTER - Failed to create material: " + _get_error_description(error))

func _find_standard_shader() -> String:
	"""Search for standard.gdshader with caching"""
	if not _cached_shader_path.is_empty():
		return _cached_shader_path

	var dir = DirAccess.open("res://")
	if dir == null:
		return ""

	return _search_for_shader_recursive(dir)

func _search_for_shader_recursive(dir: DirAccess) -> String:
	"""Recursively search for the standard shader in subdirectories"""
	dir.list_dir_begin()
	var file_name = dir.get_next()

	while file_name != "":
		var current_path = dir.get_current_dir() + "/" + file_name

		if file_name == _get_standard_shader_name():
			dir.list_dir_end()
			return current_path
		elif dir.current_is_dir() and not file_name.begins_with("."):
			var subdir = DirAccess.open(current_path)
			if subdir:
				var result = _search_for_shader_recursive(subdir)
				if not result.is_empty():
					dir.list_dir_end()
					return result

		file_name = dir.get_next()

	dir.list_dir_end()
	return ""

func _load_textures_for_material(material: ShaderMaterial, textures_dir: String) -> void:
	"""Load textures for material based on naming patterns"""
	if not DirAccess.dir_exists_absolute(textures_dir):
		return

	var dir = DirAccess.open(textures_dir)
	if dir == null:
		return

	var found_files = _get_texture_files_in_directory(dir)

	# Look for any texture with the appropriate suffixes
	var texture_patterns = _get_texture_patterns()
	for texture_param_name in texture_patterns.keys():
		var suffix = texture_patterns[texture_param_name]

		for file_name in found_files:
			for ext in _get_valid_texture_formats():
				if file_name.ends_with(suffix + ext) and file_name.begins_with(_get_texture_prefix()):
					var texture_path = textures_dir + "/" + file_name
					var texture = load(texture_path)

					if texture != null:
						material.set_shader_parameter(texture_param_name, texture)
						break

func _get_texture_files_in_directory(dir: DirAccess) -> Array:
	"""Get all texture files in a directory"""
	var found_files = []
	dir.list_dir_begin()
	var file = dir.get_next()

	while file != "":
		if not dir.current_is_dir() and file.begins_with(_get_texture_prefix()):
			for ext in _get_valid_texture_formats():
				if file.ends_with(ext):
					found_files.append(file)
					break
		file = dir.get_next()

	dir.list_dir_end()
	return found_files

func _extract_meshes(
	mesh_data: Array,
	output_dir: String,
	source_path: String,
	materials_dir: String,
	textures_dir: String,
	mesh_attributes: Array,
	mesh_prefix: String,
	create_materials: bool = true
) -> Array:
	"""Extract meshes from mesh_data and create TRES (shared function for both static and skinned)"""
	var extracted_meshes = []

	for i in range(mesh_data.size()):
		var mesh_info = mesh_data[i]
		var mesh = mesh_info["mesh"]

		if mesh == null:
			continue

		var final_mesh_name = mesh_prefix + mesh_info["name"]

		# Process mesh metadata and materials
		_process_mesh_metadata(mesh, source_path, mesh_attributes, i)
		_apply_mesh_material(mesh, mesh_info, materials_dir, textures_dir, create_materials)

		# Save the mesh
		var mesh_path = output_dir + "/" + final_mesh_name + ".tres"
		var error = ResourceSaver.save(mesh, mesh_path)

		if error == Error.OK:
			_update_resource_cache(mesh_path)
			var mesh_info_dict = {
				"name": final_mesh_name,
				"path": mesh_path,
				"transform": mesh_info.get("transform", Transform3D.IDENTITY),
				"skin_data": mesh_info.get("skin_data")  # For skinned meshes
			}
			extracted_meshes.append(mesh_info_dict)

	return extracted_meshes

func _process_mesh_metadata(mesh: Mesh, source_path: String, mesh_attributes: Array, index: int) -> void:
	"""Process and add metadata to mesh"""
	mesh.set_meta("source_path", source_path)
	if index < mesh_attributes.size() and mesh_attributes[index] != null:
		var attributes = mesh_attributes[index] as Dictionary
		if attributes.size() > 0:
			mesh.set_meta("attributes", attributes)

func _apply_mesh_material(mesh: Mesh, mesh_info: Dictionary, materials_dir: String, textures_dir: String, create_materials: bool) -> void:
	"""Apply material to mesh based on import selection"""
	if create_materials:
		var material_name = _get_material_name(mesh_info)
		var material_path = materials_dir + "/" + material_name + ".tres"
		_create_material(material_path, textures_dir)

		if FileAccess.file_exists(material_path):
			var material = load(material_path)
			if material != null:
				mesh.surface_set_material(0, material)
	else:
		# Use Godot's default material
		var default_material = StandardMaterial3D.new()
		mesh.surface_set_material(0, default_material)

func _show_validation_error(source_file: String) -> void:
	"""Show validation error dialog when filename validation fails"""
	var error_dialog = AcceptDialog.new()
	error_dialog.title = "Mesh Importer - Validation Error"
	error_dialog.size = Vector2i(500, 300)

	var vbox = VBoxContainer.new()
	error_dialog.add_child(vbox)

	# Error title
	var title = Label.new()
	title.text = "❌ Invalid File Name"
	title.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))
	title.add_theme_font_size_override("font_size", 20)
	vbox.add_child(title)

	# File path
	var file_label = Label.new()
	file_label.text = "\nFile: " + source_file
	file_label.add_theme_font_size_override("font_size", 18)
	file_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	vbox.add_child(file_label)

	# Expected format
	var expected_label = Label.new()
	expected_label.text = "Optional prefixes: " + str(_get_valid_prefixes())
	expected_label.add_theme_font_size_override("font_size", 18)
	expected_label.add_theme_color_override("font_color", Color(0.8, 1.0, 0.8))
	vbox.add_child(expected_label)

	# Instructions
	var instructions = Label.new()
	instructions.text = "\nPrefixes are optional - the mesh type will be auto-detected.\n\nExamples:\n• MyMesh.fbx (auto-detected as static or skinned)\n• SM_MyMesh.fbx (explicitly static)\n• SKM_MyCharacter.fbx (explicitly skinned)"
	instructions.add_theme_font_size_override("font_size", 18)
	instructions.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	vbox.add_child(instructions)

	# Set button text
	error_dialog.get_ok_button().text = "OK"
	error_dialog.confirmed.connect(func(): _handle_validation_error_confirmed(source_file))

	# Show the dialog
	EditorInterface.get_base_control().add_child(error_dialog)
	error_dialog.popup_centered()

func _show_unsupported_format_error(source_file: String) -> void:
	"""Show unsupported format error dialog"""
	var error_dialog = AcceptDialog.new()
	error_dialog.title = "Mesh Importer - Unsupported Format"
	error_dialog.size = Vector2i(500, 300)

	var vbox = VBoxContainer.new()
	error_dialog.add_child(vbox)

	# Error title
	var title = Label.new()
	title.text = "❌ Unsupported File Format"
	title.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))
	title.add_theme_font_size_override("font_size", 20)
	vbox.add_child(title)

	# File path
	var file_label = Label.new()
	file_label.text = "\nFile: " + source_file
	file_label.add_theme_font_size_override("font_size", 18)
	file_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	vbox.add_child(file_label)

	# Current format
	var current_format = _get_file_extension(source_file)
	var format_label = Label.new()
	format_label.text = "Current format: " + current_format
	format_label.add_theme_font_size_override("font_size", 16)
	format_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.8))
	vbox.add_child(format_label)

	# Supported formats
	var formats_label = Label.new()
	var supported_formats = _get_supported_format()
	formats_label.text = "Supported formats: " + ", ".join(supported_formats)
	formats_label.add_theme_font_size_override("font_size", 16)
	formats_label.add_theme_color_override("font_color", Color(0.8, 1.0, 0.8))
	vbox.add_child(formats_label)

	# Instructions
	var instructions = Label.new()
	instructions.text = "\nPlease convert your file to a supported format and try importing again."
	instructions.add_theme_font_size_override("font_size", 16)
	instructions.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	vbox.add_child(instructions)

	# Set button text
	error_dialog.get_ok_button().text = "OK"
	error_dialog.confirmed.connect(func(): _handle_unsupported_format_confirmed(source_file))

	# Show the dialog
	EditorInterface.get_base_control().add_child(error_dialog)
	error_dialog.popup_centered()

func _handle_unsupported_format_confirmed(source_file: String) -> void:
	"""Handle confirmation of unsupported format error dialog"""
	_delete_imported_file(source_file, [])

func _handle_validation_error_confirmed(source_file: String) -> void:
	"""Handle when user confirms the validation error dialog"""
	_delete_imported_file(source_file, [])

func _show_content_mismatch_error(source_file: String, prefix: String, actual_type: String) -> void:
	"""Show content mismatch error dialog when filename prefix doesn't match content"""
	var error_dialog = AcceptDialog.new()
	error_dialog.title = "Mesh Importer - Content Type Mismatch Error"
	error_dialog.size = Vector2i(550, 350)

	var vbox = VBoxContainer.new()
	error_dialog.add_child(vbox)

	# Error title
	var title = Label.new()
	title.text = "⚠️ Content Type Mismatch Detected"
	title.add_theme_color_override("font_color", Color(1.0, 0.7, 0.0))
	title.add_theme_font_size_override("font_size", 20)
	vbox.add_child(title)

	# File path
	var file_label = Label.new()
	file_label.text = "\nFile: " + source_file
	file_label.add_theme_font_size_override("font_size", 18)
	file_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	vbox.add_child(file_label)

	# Mismatch details
	var mismatch_label = Label.new()
	mismatch_label.text = "\nCurrent Filename Prefix: '" + prefix + "_'"
	mismatch_label.add_theme_font_size_override("font_size", 18)
	mismatch_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.8))
	vbox.add_child(mismatch_label)

	var content_label = Label.new()
	if actual_type == "static":
		content_label.text = "Actual Content: static mesh (no skeleton found)"
	else:
		content_label.text = "Actual Content: skinned mesh (skeleton found)"
	content_label.add_theme_font_size_override("font_size", 18)
	content_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.8))
	vbox.add_child(content_label)

	# Instructions
	var instructions = Label.new()
	if prefix == "SKM":
		instructions.text = "\nThis file contains static mesh data but is named as a skinned mesh.\n\nPlease rename your file by using the 'SM_' prefix (for static meshes):\n• SM_MyHouse.fbx"
	else:
		instructions.text = "\nThis file contains skinned mesh data but is named as a static mesh.\n\nPlease rename your file by using the 'SKM_' prefix (for skinned meshes):\n• SKM_MyCharacter.fbx"

	instructions.add_theme_font_size_override("font_size", 16)
	instructions.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	vbox.add_child(instructions)

	# Set button text
	error_dialog.get_ok_button().text = "OK"
	error_dialog.confirmed.connect(func(): _handle_content_mismatch_confirmed(source_file))

	# Show the dialog
	EditorInterface.get_base_control().add_child(error_dialog)
	error_dialog.popup_centered()

func _handle_content_mismatch_confirmed(source_file: String) -> void:
	"""Handle when user confirms the content mismatch error dialog"""
	_delete_imported_file(source_file, [])

func _on_anim_only_toggled(pressed: bool, checkboxes: Array) -> void:
	"""Handle Animation Only checkbox toggle - disable/enable other checkboxes"""
	for checkbox in checkboxes:
		if pressed:
			checkbox.button_pressed = false
			checkbox.disabled = true
		else:
			checkbox.disabled = false

func _on_non_anim_only_toggled(pressed: bool, animation_only_cb: CheckBox) -> void:
	"""Handle non-anim-only checkbox toggle - disable Animation Only when any other checkbox is checked"""
	if pressed:
		# Uncheck and disable Animation Only
		animation_only_cb.button_pressed = false
		animation_only_cb.disabled = true
	else:
		# Enable Animation Only
		animation_only_cb.disabled = false

func _on_default_import_toggled(pressed: bool, all_checkboxes: Array) -> void:
	"""Handle Import as-is checkbox toggle - disable/enable all other checkboxes"""
	if pressed:
		# Uncheck and disable all other checkboxes
		for checkbox in all_checkboxes:
			checkbox.button_pressed = false
			checkbox.disabled = true
	else:
		# Enable all other checkboxes
		for checkbox in all_checkboxes:
			checkbox.disabled = false

func _on_non_default_import_toggled(pressed: bool, default_import_cb: CheckBox) -> void:
	"""Handle any checkbox toggle - disable Import as-is when any other checkbox is checked"""
	if pressed:
		# Uncheck and disable Import as-is
		default_import_cb.button_pressed = false
		default_import_cb.disabled = true
	else:
		# Enable Import as-is
		default_import_cb.disabled = false

func _update_structure_preview(scene_data: Dictionary, structure_label: Label, dir_path: String, base_name: String, mesh_data: Array, staticbody3d_data: Array, mesh_type: String = "skinned") -> void:
	"""Update the directory structure preview based on current checkbox selections"""
	var is_animation_only = _is_animation_only_mode(scene_data)
	var is_default_import = is_default_import_mode(scene_data)

	var structure_text = "📁 " + dir_path + "/\n"

	if is_default_import:
		# Import as-is: use Godot default import, no custom processing
		var source_file = scene_data.get("source_file", "")
		if not source_file.is_empty():
			var file_name = source_file.get_file()
			structure_text += "  📄 " + file_name + "\n"
	elif is_animation_only:
		structure_text += "  📄 " + base_name + ".tres\n"
	else:
		structure_text += _build_regular_structure_preview(scene_data, base_name, mesh_data, staticbody3d_data, mesh_type)

	structure_label.text = structure_text

func _is_animation_only_mode(scene_data: Dictionary) -> bool:
	"""Check if animation only mode is enabled"""
	var animation_only = scene_data.get("animation_only", null)
	return animation_only != null and animation_only.button_pressed

func is_default_import_mode(scene_data: Dictionary) -> bool:
	"""Check if import as-is mode is enabled"""
	var default_import = scene_data.get("default_import", null)
	return default_import != null and default_import.button_pressed

func _build_regular_structure_preview(scene_data: Dictionary, base_name: String, mesh_data: Array, staticbody3d_data: Array, mesh_type: String) -> String:
	"""Build the regular directory structure preview"""
	var structure_text = ""

	# Get checkbox states
	var create_scene = scene_data["create_scene"].button_pressed
	var create_materials = scene_data["create_materials"].button_pressed
	var create_textures = scene_data["create_textures"].button_pressed
	var create_animations = scene_data.get("create_animations", null)
	var create_animation_library = scene_data.get("create_animation_library", null)

	# Get meshes and materials
	var materials = _extract_material_names(mesh_data)
	var meshes = _extract_mesh_names(mesh_data, mesh_type)

	# Add mesh directory
	structure_text += _build_mesh_dir_preview(meshes)

	# Add materials directory
	if create_materials and materials.size() > 0:
		structure_text += _build_material_dir_preview(materials)

	# Add textures directory
	if create_textures:
		structure_text += "  📁 Textures/\n"

	# Add animation directories (skinned meshes only)
	var create_skeleton = scene_data.get("create_skeleton", null)
	structure_text += _build_animation_dir_preview(create_animations, create_animation_library, create_skeleton, base_name)

	# Add scene file
	if create_scene:
		structure_text += _build_scene_dir_preview(scene_data["source_file"], base_name, staticbody3d_data)

	return structure_text

func _extract_material_names(mesh_data: Array) -> Array:
	"""Extract unique material names from mesh data"""
	var materials = []
	for mesh_info in mesh_data:
		var material_name = _get_material_name(mesh_info)
		if not material_name in materials:
			materials.append(material_name)
	return materials

func _extract_mesh_names(mesh_data: Array, mesh_type: String) -> Array:
	"""Extract mesh names with proper prefix"""
	var meshes = []
	for mesh_info in mesh_data:
		var mesh_name = _get_mesh_prefix(mesh_type) + mesh_info["name"]
		meshes.append(mesh_name)
	return meshes

func _build_mesh_dir_preview(meshes: Array) -> String:
	"""Build mesh directory preview text"""
	if meshes.size() == 0:
		return ""

	var text = "  📁 Mesh/\n"
	for mesh_name in meshes:
		text += "    📄 " + mesh_name + ".tres\n"
	return text

func _build_material_dir_preview(materials: Array) -> String:
	"""Build materials directory preview text"""
	var text = "  📁 Materials/\n"
	for material_name in materials:
		text += "    📄 " + material_name + ".tres\n"
	return text

func _build_animation_dir_preview(create_animations: CheckBox, create_animation_library: CheckBox, create_skeleton: CheckBox, base_name: String) -> String:
	"""Build animation directory preview text"""
	if create_animations == null or create_animation_library == null or create_skeleton == null:
		return ""

	var create_animations_pressed = create_animations.button_pressed
	var create_animation_library_pressed = create_animation_library.button_pressed
	var create_skeleton_pressed = create_skeleton.button_pressed

	if not create_animations_pressed and not create_animation_library_pressed and not create_skeleton_pressed:
		return ""

	var text = "  📁 Animation/\n"
	if create_skeleton_pressed:
		text += "    📁 Skeleton/\n"
		text += "      📄 SK_" + base_name + ".tscn\n"
	if create_animations_pressed:
		text += "    📄 " + base_name + "_[AnimationName].tres\n"
	if create_animation_library_pressed:
		text += "    📁 AnimationLibrary/\n"
		text += "      📄 ANIM_Shared" + base_name + "Lib.tres\n"
	return text

func _build_scene_dir_preview(source_file: String, base_name: String, staticbody3d_data: Array) -> String:
	"""Build scene file preview text"""
	var scene_name = _get_scene_name(source_file, base_name)
	var text = "  📄 " + scene_name
	var staticbody_count = staticbody3d_data.size()
	if staticbody_count > 0:
		text += "\n   (includes " + str(staticbody_count) + " StaticBody3D node(s) with children)"
	return text

func _collect_for_batch_import(scene_data: Dictionary) -> void:
	"""Collect files for batch import using persistent node"""
	var base_control = EditorInterface.get_base_control()
	var manager = base_control.get_node_or_null("MeshImporterBatchManager")

	if manager == null:
		# Create manager node
		manager = Node.new()
		manager.name = "MeshImporterBatchManager"
		manager.set_meta("pending_imports", [])
		base_control.add_child(manager)

	# Store reference to this script instance
	manager.set_meta("importer_script", self)

	# Add to pending imports
	var pending = manager.get_meta("pending_imports", [])
	pending.append(scene_data)
	manager.set_meta("pending_imports", pending)

	# Get or create timer
	var timer = manager.get_node_or_null("BatchImportTimer")
	if timer == null:
		timer = Timer.new()
		timer.name = "BatchImportTimer"
		timer.wait_time = 0.5
		timer.one_shot = true
		# Use call_deferred to ensure we can access the script instance
		timer.timeout.connect(func():
			if not is_instance_valid(manager):
				return
			var importer = manager.get_meta("importer_script", null)
			if importer and is_instance_valid(importer):
				importer.call_deferred("_process_batch_import", manager)
			else:
				# Fallback: try to get importer from base control
				var fallback_base = EditorInterface.get_base_control()
				var fallback_manager = fallback_base.get_node_or_null("MeshImporterBatchManager")
				if fallback_manager:
					var fallback_importer = fallback_manager.get_meta("importer_script", null)
					if fallback_importer and is_instance_valid(fallback_importer):
						fallback_importer.call_deferred("_process_batch_import", fallback_manager)
		)
		manager.add_child(timer)

	# Reset timer each time a file is added
	timer.stop()
	timer.start()

func _process_batch_import(manager: Node) -> void:
	"""Process collected files - show dialog once for multiple improted files"""
	if not is_instance_valid(manager):
		return

	var pending = manager.get_meta("pending_imports", [])
	if pending.is_empty():
		return

	var files = pending.duplicate()
	manager.set_meta("pending_imports", [])

	# Clean up all timers
	var batch_timer = manager.get_node_or_null("BatchImportTimer")
	if batch_timer:
		batch_timer.queue_free()
	var scan_timer = manager.get_node_or_null("BatchScanWaitTimer")
	if scan_timer:
		scan_timer.queue_free()
	var refresh_wait_timer = manager.get_node_or_null("BatchRefreshTimer")
	if refresh_wait_timer:
		refresh_wait_timer.queue_free()

	# Wait for filesystem scan to complete before showing dialogs
	var filesystem = EditorInterface.get_resource_filesystem()
	if filesystem.is_scanning():
		# Still scanning, wait and check again
		var check_timer = Timer.new()
		check_timer.name = "BatchScanWaitTimer"
		check_timer.wait_time = 0.3
		check_timer.one_shot = true
		check_timer.timeout.connect(func():
			check_timer.queue_free()
			call_deferred("_process_batch_import", manager)
		)
		manager.add_child(check_timer)
		check_timer.start()
		return

	# Refresh filesystem to ensure all files are properly imported before processing
	_refresh_editor_filesystem()

	# Wait a moment for refresh to complete before showing dialogs
	var refresh_timer = Timer.new()
	refresh_timer.name = "BatchRefreshTimer"
	refresh_timer.wait_time = 0.5
	refresh_timer.one_shot = true
	refresh_timer.timeout.connect(func():
		refresh_timer.queue_free()
		_show_dialogs(manager, files)
	)
	manager.add_child(refresh_timer)
	refresh_timer.start()

func _show_dialogs(manager: Node, files: Array) -> void:
	"""Show dialogs for files after refresh"""
	if not is_instance_valid(manager) or files.is_empty():
		return

	if files.size() > 1:
		# Multiple files - separate by type and batch import
		var skinned_files = []
		var static_files = []

		for file_data in files:
			var prefix = file_data.get("validation_result", {}).get("prefix", "")
			if prefix == "SKM":
				skinned_files.append(file_data)
			else:
				static_files.append(file_data)

		# Process skinned batch if any
		if skinned_files.size() > 1:
			var first_skinned = skinned_files[0]
			first_skinned["is_batch_import"] = true
			first_skinned["batch_files"] = skinned_files
			call_deferred("_show_generation_preview_skinned", first_skinned)
		elif skinned_files.size() == 1:
			call_deferred("_show_generation_preview_skinned", skinned_files[0])

		# Process static batch if any
		if static_files.size() > 1:
			var first_static = static_files[0]
			first_static["is_batch_import"] = true
			first_static["batch_files"] = static_files
			call_deferred("_show_generation_preview_static", first_static)
		elif static_files.size() == 1:
			call_deferred("_show_generation_preview_static", static_files[0])
	else:
		# Single file - normal import
		for scene_data in files:
			var preview_function = "_show_generation_preview_skinned" if scene_data.get("validation_result", {}).get("prefix", "") == "SKM" else "_show_generation_preview_static"
			call_deferred(preview_function, scene_data)

func _animation_only_import(scene_data: Dictionary) -> void:
	"""Run the "custom_fbx_import.gd" logic using pre-extracted animation data"""
	var file_path = scene_data["source_file"]
	var base_name = _get_base_name(file_path.get_file().get_basename())
	var dir_path = file_path.get_base_dir()
	var animation_data = scene_data.get("animation_data", null)
	var selected_library_path = scene_data.get("selected_library_path", "")

	if animation_data == null:
		push_error("🔧 MESH IMPORTER - Animation data not available for extraction")
		_delete_imported_file(file_path, scene_data["existing_files"])
		return

	# Get the first animation from the pre-extracted animation data
	var animations = animation_data.get("animations", {})
	if animations.is_empty():
		push_warning("🔧 MESH IMPORTER - No animations found in animation data for file: %s" % file_path)
		_delete_imported_file(file_path, scene_data["existing_files"])
		return

	# Get the first animation (same logic as custom_fbx_import.gd)
	var anim_keys = animations.keys()
	if anim_keys.is_empty():
		push_error("🔧 MESH IMPORTER - Animation keys array is empty despite animations not being empty")
		_delete_imported_file(file_path, scene_data["existing_files"])
		return

	var anim_name = anim_keys[0]
	var animation = animations[anim_name]


	var save_path: String = dir_path + "/" + base_name + ".tres"
	var result: Error = ResourceSaver.save(animation, save_path)

	if result == OK:
		_update_resource_cache(save_path)

		# If library is selected, add the saved animation to it
		if not selected_library_path.is_empty() and FileAccess.file_exists(selected_library_path):
			_add_anim_to_existing_library(selected_library_path, save_path, base_name)
	else:
		push_error("🔧 MESH IMPORTER - Failed to save animation as .tres to: " + save_path)

	# Clean up
	_delete_imported_file(file_path, scene_data["existing_files"])
	_refresh_editor_filesystem()

func _find_animation_player(node: Node) -> AnimationPlayer:
	"""Recursively searches for the first AnimationPlayer node in the imported scene"""
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		if child is Node:
			var found: AnimationPlayer = _find_animation_player(child)
			if found != null:
				return found
	return null

func _handle_import_cancellation() -> void:
	"""Handle when user cancels the import by closing the preview window"""
	# On cancellation, just refresh the filesystem - don't delete the file
	# The file will remain and use Godot's built-in import (no custom processing)
	_refresh_editor_filesystem()

func _delete_imported_file(file_path: String, existing_files: Array = []) -> void:
	"""Delete the original imported file, its .import file, and files that were extracted during import"""
	var absolute_path = ProjectSettings.globalize_path(file_path)
	var import_path = absolute_path + ".import"
	var files_deleted = false

	# Delete the main file
	if FileAccess.file_exists(absolute_path):
		var error = DirAccess.remove_absolute(absolute_path)
		if error == OK:
			files_deleted = true

	# Delete the .import file
	if FileAccess.file_exists(import_path):
		var error = DirAccess.remove_absolute(import_path)
		if error == OK:
			files_deleted = true

	# Delete extracted files from the imported file
	var current_files = _get_existing_files_in_dir(file_path.get_base_dir())
	var deleted_files = []
	for current_file in current_files:
		# Only delete files that are NOT in the existing_files list AND are not script generated files
		if current_file not in existing_files:
			var filename = current_file.get_file()
			if not filename.ends_with(".tscn") and not filename.ends_with(".tres"):
				if FileAccess.file_exists(current_file):
					var error = DirAccess.remove_absolute(current_file)
					if error == OK:
						files_deleted = true
						deleted_files.append(filename)

	# Refresh filesystem if any files were deleted
	if files_deleted and EditorInterface:
		EditorInterface.get_resource_filesystem().scan()

func _get_existing_files_in_dir(dir_path: String) -> Array:
	"""Get all exisitng files currently in the directory before post import processing"""
	var current_files = []

	if not DirAccess.dir_exists_absolute(dir_path):
		return current_files

	var dir = DirAccess.open(dir_path)
	if dir == null:
		return current_files

	dir.list_dir_begin()
	var file = dir.get_next()
	while file != "":
		if not dir.current_is_dir():
			var file_path = dir_path + "/" + file
			current_files.append(file_path)
		file = dir.get_next()
	dir.list_dir_end()

	return current_files

func _update_resource_cache(resource_path: String) -> void:
	"""Force reload a resource from disk to update the cache"""
	if resource_path.is_empty():
		return

	# Force reload the resource to update cache
	ResourceLoader.load(resource_path, "", ResourceLoader.CACHE_MODE_REPLACE)

func _browse_animation_library(label: Label, clear_btn: Button, scene_data: Dictionary, preview_dialog: AcceptDialog) -> void:
	"""Open file dialog to browse for existing animation library"""
	# Close the preview dialog temporarily to avoid exclusive window error
	if preview_dialog and preview_dialog.visible:
		preview_dialog.hide()

	var file_dialog = EditorFileDialog.new()
	file_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	file_dialog.add_filter("*.tres", "Animation Library")
	file_dialog.title = "Select Animation Library"
	file_dialog.current_dir = "res://"

	file_dialog.file_selected.connect(func(path: String):
		# Validate that the selected file is an AnimationLibrary
		var resource = load(path)
		if resource == null:
			push_error("🔧 MESH IMPORTER - Failed to load file: " + path)
			label.text = "  Invalid file"
			label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))
			clear_btn.visible = false
		elif not resource is AnimationLibrary:
			push_error("🔧 MESH IMPORTER - Selected file is not an AnimationLibrary: " + path)
			label.text = "  Not an AnimationLibrary"
			label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.3))
			clear_btn.visible = false
		else:
			# Valid AnimationLibrary selected
			scene_data["selected_library_path"] = path
			var filename = path.get_file()
			label.text = "  " + filename
			label.add_theme_color_override("font_color", Color(0.8, 1.0, 0.8))
			clear_btn.visible = true

		# Reopen the preview dialog
		if preview_dialog:
			call_deferred("_reopen_preview_dialog", preview_dialog)

		file_dialog.queue_free()
	)

	file_dialog.canceled.connect(func():
		# Reopen the preview dialog
		if preview_dialog:
			call_deferred("_reopen_preview_dialog", preview_dialog)
		file_dialog.queue_free()
	)

	EditorInterface.get_base_control().add_child(file_dialog)
	file_dialog.popup_centered_ratio(0.75)

func _reopen_preview_dialog(preview_dialog: AcceptDialog) -> void:
	"""Reopen a preview dialog after file dialog closes"""
	if preview_dialog and is_instance_valid(preview_dialog):
		preview_dialog.popup_centered()

func _clear_selected_library(label: Label, clear_btn: Button, scene_data: Dictionary) -> void:
	"""Clear the selected library"""
	scene_data["selected_library_path"] = ""
	label.text = ""
	clear_btn.visible = false

func _refresh_editor_filesystem():
	"""Refresh the editor to ensure the FileSystem dock updates immediately"""
	if EditorInterface:
		EditorInterface.get_resource_filesystem().scan()

func _get_error_description(error_code: int) -> String:
	"""Get the error description from the error code"""
	var error_descriptions = {
		Error.FAILED: "FAILED - Generic error",
		Error.ERR_UNAVAILABLE: "ERR_UNAVAILABLE - Resource unavailable",
		Error.ERR_UNCONFIGURED: "ERR_UNCONFIGURED - Resource not configured",
		Error.ERR_UNAUTHORIZED: "ERR_UNAUTHORIZED - Unauthorized access",
		Error.ERR_PARAMETER_RANGE_ERROR: "ERR_PARAMETER_RANGE_ERROR - Parameter out of range",
		Error.ERR_OUT_OF_MEMORY: "ERR_OUT_OF_MEMORY - Out of memory",
		Error.ERR_FILE_NOT_FOUND: "ERR_FILE_NOT_FOUND - File not found",
		Error.ERR_FILE_BAD_DRIVE: "ERR_FILE_BAD_DRIVE - Bad drive",
		Error.ERR_FILE_BAD_PATH: "ERR_FILE_BAD_PATH - Bad path",
		Error.ERR_FILE_NO_PERMISSION: "ERR_FILE_NO_PERMISSION - No permission",
		Error.ERR_FILE_ALREADY_IN_USE: "ERR_FILE_ALREADY_IN_USE - File already in use",
		Error.ERR_FILE_CANT_OPEN: "ERR_FILE_CANT_OPEN - Can't open file",
		Error.ERR_FILE_CANT_WRITE: "ERR_FILE_CANT_WRITE - Can't write to file",
		Error.ERR_FILE_CANT_READ: "ERR_FILE_CANT_READ - Can't read file",
		Error.ERR_FILE_UNRECOGNIZED: "ERR_FILE_UNRECOGNIZED - Unrecognized file",
		Error.ERR_FILE_CORRUPT: "ERR_FILE_CORRUPT - File corrupt",
		Error.ERR_FILE_MISSING_DEPENDENCIES: "ERR_FILE_MISSING_DEPENDENCIES - Missing dependencies",
		Error.ERR_FILE_EOF: "ERR_FILE_EOF - End of file",
		Error.ERR_CANT_OPEN: "ERR_CANT_OPEN - Can't open",
		Error.ERR_CANT_CREATE: "ERR_CANT_CREATE - Can't create"
	}

	return error_descriptions.get(error_code, "Unknown error code: " + str(error_code))

# =============================================================================
# STATIC MESH PROCESSING FUNCTIONS
# =============================================================================

func _process_static_mesh(scene: Node, source_file: String, validation_result: Dictionary) -> Dictionary:
	"""Extract mesh data before scene gets freed"""
	var mesh_instances = _find_mesh_instances(scene)
	var mesh_data = []

	for mesh_instance in mesh_instances:
		if mesh_instance.mesh != null:
			mesh_data.append({
				"name": mesh_instance.name,
				"mesh": mesh_instance.mesh,
				"material": (
					mesh_instance.mesh.surface_get_material(0)
					if mesh_instance.mesh.get_surface_count() > 0
					else null
				),
				"transform": mesh_instance.transform
			})

	var staticbody3d_data = _extract_staticbody3d_data(scene)

	# Track all files before they get moved/processed
	var dir_path = source_file.get_base_dir()
	var existing_files = _get_existing_files_in_dir(dir_path)

	return {
		"mesh_data": mesh_data,
		"staticbody3d_data": staticbody3d_data,
		"source_file": source_file,
		"validation_result": validation_result,
		"existing_files": existing_files
	}

func _show_generation_preview_static(scene_data: Dictionary) -> void:
	"""Create a import result preview window with auto-generated resources, scene and directory structure"""
	var file_path = scene_data["source_file"]
	var mesh_data = scene_data["mesh_data"]
	var is_batch = scene_data.get("is_batch_import", false)
	var batch_files = scene_data.get("batch_files", [])

	# UI Elements
	var preview_dialog = AcceptDialog.new()
	preview_dialog.title = "M42 Static Mesh Importer - Options and Preview"
	preview_dialog.size = Vector2i(600, 500)

	var vbox = VBoxContainer.new()
	preview_dialog.add_child(vbox)

	# Title
	var title = Label.new()
	if is_batch and batch_files.size() > 1:
		title.text = "Batch Import " + str(batch_files.size()) + " File(s)"
	else:
		title.text = "Import Options for -\n " + file_path
	title.add_theme_color_override("font_color", Color(0.8, 1.0, 0.8))
	title.add_theme_font_size_override("font_size", 20)
	vbox.add_child(title)

	# Show file list for batch
	if is_batch and batch_files.size() > 1:
		var files_label = Label.new()
		files_label.text = "\nFiles:"
		files_label.add_theme_font_size_override("font_size", 16)
		vbox.add_child(files_label)

		var files_list = Label.new()
		var files_text = ""
		for i in range(batch_files.size()):
			var fpath = batch_files[i]["source_file"]
			files_text += "  " + str(i + 1) + ". " + fpath.get_file() + "\n"
		files_list.text = files_text
		files_list.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))

		var scroll_container = ScrollContainer.new()
		scroll_container.custom_minimum_size = Vector2(0, 100)
		scroll_container.add_child(files_list)
		vbox.add_child(scroll_container)

	# Resource options
	var options_label = Label.new()
	options_label.text = "\nSelect Assets to Create:"
	options_label.add_theme_font_size_override("font_size", 18)
	vbox.add_child(options_label)

	# Create checkboxes for each resource type
	var create_scene_cb = CheckBox.new()
	create_scene_cb.text = "Scene (.tscn)"
	create_scene_cb.button_pressed = true
	vbox.add_child(create_scene_cb)

	var create_materials_cb = CheckBox.new()
	create_materials_cb.text = "Materials (.tres)"
	create_materials_cb.button_pressed = true
	vbox.add_child(create_materials_cb)

	var create_textures_cb = CheckBox.new()
	create_textures_cb.text = "Textures folder"
	create_textures_cb.button_pressed = true
	vbox.add_child(create_textures_cb)

	# Add divider
	var separator = HSeparator.new()
	vbox.add_child(separator)

	# Import as-is option
	var default_import_cb = CheckBox.new()
	default_import_cb.text = "Godot Default Import (no custom processing)"
	default_import_cb.button_pressed = false
	vbox.add_child(default_import_cb)

	# Directory structure
	var dir_label = Label.new()
	dir_label.text = "\nDirectory Structure Preview:"
	dir_label.add_theme_font_size_override("font_size", 18)
	vbox.add_child(dir_label)

	var dir_path = file_path.get_base_dir()
	var base_name = _get_base_name(file_path.get_file().get_basename())

	# Get StaticBody3D data for preview
	var staticbody3d_data = scene_data.get("staticbody3d_data", [])

	# Create structure label (will be updated by _update_structure_preview)
	var structure_label = Label.new()
	structure_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	structure_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	structure_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# Wrap in ScrollContainer for long content
	var scroll_container = ScrollContainer.new()
	scroll_container.custom_minimum_size = Vector2(0, 200)
	scroll_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll_container.add_child(structure_label)
	vbox.add_child(scroll_container)

	# Collect all checkboxes for import as-is handler
	var all_checkboxes = [create_scene_cb, create_materials_cb, create_textures_cb]

	# Connect Import as-is checkbox to disable/enable others and update preview
	default_import_cb.toggled.connect(func(pressed): _on_default_import_toggled(pressed, all_checkboxes))
	default_import_cb.toggled.connect(func(pressed): _update_structure_preview(scene_data, structure_label, dir_path, base_name, mesh_data, staticbody3d_data, "static"))

	# Helper function to connect checkbox with common handlers for static mesh
	var connect_static_checkbox_handlers = func(checkbox: CheckBox):
		checkbox.toggled.connect(func(pressed): _on_non_default_import_toggled(pressed, default_import_cb))
		checkbox.toggled.connect(func(pressed): _update_structure_preview(scene_data, structure_label, dir_path, base_name, mesh_data, staticbody3d_data, "static"))

	# Connect other checkboxes to disable Import as-is when checked and update preview
	for checkbox in all_checkboxes:
		connect_static_checkbox_handlers.call(checkbox)

	# Store checkboxes in scene_data for later use
	scene_data["create_scene"] = create_scene_cb
	scene_data["create_materials"] = create_materials_cb
	scene_data["create_textures"] = create_textures_cb
	scene_data["default_import"] = default_import_cb

	# Set initial directory structure preview based on default checkbox states
	_update_structure_preview(scene_data, structure_label, dir_path, base_name, mesh_data, staticbody3d_data, "static")

	# Set button text and connect signals
	preview_dialog.get_ok_button().text = "Confirm to Import"
	preview_dialog.confirmed.connect(func(): _process_post_import_static(scene_data))
	preview_dialog.close_requested.connect(func(): _handle_import_cancellation())

	# Show the dialog
	EditorInterface.get_base_control().add_child(preview_dialog)
	preview_dialog.popup_centered()

func _process_batch_import_static(scene_data: Dictionary) -> void:
	"""Process batch import - apply same settings to all files"""
	var batch_files = scene_data.get("batch_files", [])
	if batch_files.is_empty():
		return

	var success_count = 0
	var error_count = 0

	# Apply settings from first file to all files
	for file_data in batch_files:
		# Copy checkbox states from first file
		file_data["create_scene"] = scene_data["create_scene"]
		file_data["create_materials"] = scene_data["create_materials"]
		file_data["create_textures"] = scene_data["create_textures"]
		file_data["default_import"] = scene_data["default_import"]

		# Process with error handling
		var file_path = file_data.get("source_file", "unknown")
		var result = _process_post_import_static(file_data)
		if result:
			success_count += 1
		else:
			error_count += 1
			push_warning("🔧 MESH IMPORTER - Failed to process file in batch: " + file_path.get_file())

	if error_count > 0:
		push_warning("🔧 MESH IMPORTER - Batch import completed: " + str(success_count) + " succeeded, " + str(error_count) + " failed")

	_refresh_editor_filesystem()

func _process_post_import_static(scene_data: Dictionary) -> bool:
	"""Process the import if user confirms"""
	var file_path = scene_data["source_file"]

	# Check if import as-is is enabled
	var default_import = scene_data.get("default_import", null)
	if default_import != null and default_import.button_pressed:
		# Import as-is: skip all processing and don't delete the file
		_refresh_editor_filesystem()
		return true

	var mesh_data = scene_data["mesh_data"]
	var base_name = _get_base_name(file_path.get_file().get_basename())

	# Get user choices from checkboxes
	var create_scene = scene_data["create_scene"].button_pressed
	var create_materials = scene_data["create_materials"].button_pressed
	var create_textures = scene_data["create_textures"].button_pressed

	# Extract source path from file
	var original_path = _extract_source_path(file_path)
	if original_path.is_empty():
		original_path = file_path

	var mesh_attributes = _extract_mesh_attributes(file_path)

	# Create directories based on user choices
	var dir_path = file_path.get_base_dir()
	var directories_to_create = []

	if create_textures:
		directories_to_create.append(_get_directory_name("textures"))
	if create_materials:
		directories_to_create.append(_get_directory_name("materials"))
	directories_to_create.append(_get_directory_name("mesh"))

	if directories_to_create.size() > 0:
		_create_directories(dir_path, directories_to_create)

	var textures_dir = dir_path + "/" + _get_directory_name("textures") if create_textures else ""
	var materials_dir = dir_path + "/" + _get_directory_name("materials") if create_materials else ""
	var mesh_dir = dir_path + "/" + _get_directory_name("mesh")

	# Extract meshes from mesh_data and create TSCN (using shared function)
	var extracted_meshes = _extract_meshes(
		mesh_data, mesh_dir, original_path, materials_dir, textures_dir, mesh_attributes, _get_mesh_prefix("static"), create_materials
	)

	if extracted_meshes.size() > 0 and create_scene:
		var staticbody3d_data = scene_data.get("staticbody3d_data", [])
		_create_scene_static(file_path, base_name, extracted_meshes, staticbody3d_data)

	var existing_files = scene_data.get("existing_files", [])
	_delete_imported_file(file_path, existing_files)

	_refresh_editor_filesystem()
	return true

func _create_scene_static(file_path: String, base_name: String, extracted_meshes: Array, staticbody3d_data: Array = []) -> String:
	"""Create the TSCN file path based on folder structure"""
	var file_dir = file_path.get_base_dir()
	var tscn_name = _get_scene_name(file_path, base_name)
	var tscn_path = file_dir + "/" + tscn_name

	var scene = PackedScene.new()
	var root_node = Node3D.new()
	root_node.name = tscn_name.get_basename()

	# Add each extracted mesh as a MeshInstance3D node
	for mesh_info in extracted_meshes:
		var mesh_name = mesh_info["name"]
		var mesh_path = mesh_info["path"]
		var original_transform = mesh_info.get("transform", Transform3D.IDENTITY)

		if not FileAccess.file_exists(mesh_path):
			continue

		var mesh_resource = load(mesh_path)
		if mesh_resource == null:
			continue

		var mesh_instance = MeshInstance3D.new()
		mesh_instance.name = mesh_name
		mesh_instance.mesh = mesh_resource
		mesh_instance.transform = original_transform

		root_node.add_child(mesh_instance)
		mesh_instance.owner = root_node

	# Add StaticBody3D nodes and their children
	_add_extracted_nodes_to_scene(root_node, staticbody3d_data)

	scene.pack(root_node)

	var result = ResourceSaver.save(scene, tscn_path, ResourceSaver.FLAG_CHANGE_PATH)
	if result == OK:
		_update_resource_cache(tscn_path)
		return tscn_path
	else:
		return ""

# =============================================================================
# SKINNED MESH PROCESSING FUNCTIONS
# =============================================================================

func _process_skinned_mesh(scene: Node, source_file: String, validation_result: Dictionary) -> Dictionary:
	"""Extract mesh data before scene gets freed (same as static mesh processing)"""
	var mesh_instances = _find_mesh_instances(scene)
	var mesh_data = []

	for mesh_instance in mesh_instances:
		if mesh_instance.mesh != null:
			var skin_data = null
			if mesh_instance.skin != null:
				skin_data = mesh_instance.skin

			mesh_data.append({
				"name": mesh_instance.name,
				"mesh": mesh_instance.mesh,
				"material": (
					mesh_instance.mesh.surface_get_material(0)
					if mesh_instance.mesh.get_surface_count() > 0
					else null
				),
				"transform": mesh_instance.transform,
				"skin_data": skin_data  # Store skin data directly instead of original instance
			})

	var staticbody3d_data = _extract_staticbody3d_data(scene)

	# Extract skeleton and animation dat while scene is still valid
	var base_name = _get_base_name(source_file.get_file().get_basename())
	var dir_path = source_file.get_base_dir()
	var anim_dir = dir_path + "/" + _get_directory_name("animation")
	var anim_lib_dir = anim_dir + "/" + _get_directory_name("animation_library")
	var skeleton_dir = anim_dir + "/" + _get_directory_name("skeleton")

	var skeleton_data = _extract_skeleton_data(scene, base_name)
	var animation_data = _extract_animation_data(scene, base_name)

	# Track all files before they get moved/processed
	var existing_files = _get_existing_files_in_dir(dir_path)

	return {
		"mesh_data": mesh_data,
		"staticbody3d_data": staticbody3d_data,
		"source_file": source_file,
		"validation_result": validation_result,
		"existing_files": existing_files,
		"skeleton_data": skeleton_data,
		"animation_data": animation_data,
		"skeleton_dir": skeleton_dir,
		"anim_lib_dir": anim_lib_dir,
		"anim_dir": anim_dir,
		"scene": scene
	}

func _show_generation_preview_skinned(scene_data: Dictionary) -> void:
	"""Create a import result preview window for skinned meshes"""
	var file_path = scene_data["source_file"]
	var mesh_data = scene_data["mesh_data"]
	var is_batch = scene_data.get("is_batch_import", false)
	var batch_files = scene_data.get("batch_files", [])

	# UI Elements
	var preview_dialog = AcceptDialog.new()
	preview_dialog.title = "M42 Skinned Mesh Importer - Options and Preview"
	preview_dialog.size = Vector2i(600, 600)

	var vbox = VBoxContainer.new()
	preview_dialog.add_child(vbox)

	# Title
	var title = Label.new()
	if is_batch and batch_files.size() > 1:
		title.text = "Batch Import " + str(batch_files.size()) + " File(s)"
	else:
		title.text = "Import Options for -\n " + file_path
	title.add_theme_color_override("font_color", Color(0.8, 1.0, 0.8))
	title.add_theme_font_size_override("font_size", 20)
	vbox.add_child(title)

	# Show file list for batch
	if is_batch and batch_files.size() > 1:
		var files_label = Label.new()
		files_label.text = "\nFiles:"
		files_label.add_theme_font_size_override("font_size", 16)
		vbox.add_child(files_label)

		var files_list = Label.new()
		var files_text = ""
		for i in range(batch_files.size()):
			var fpath = batch_files[i]["source_file"]
			files_text += "  " + str(i + 1) + ". " + fpath.get_file() + "\n"
		files_list.text = files_text
		files_list.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))

		var scroll_container = ScrollContainer.new()
		scroll_container.custom_minimum_size = Vector2(0, 100)
		scroll_container.add_child(files_list)
		vbox.add_child(scroll_container)

	# Resource options
	var options_label = Label.new()
	options_label.text = "\nSelect Assets to Create:"
	options_label.add_theme_font_size_override("font_size", 18)
	vbox.add_child(options_label)

	# Check if this is an animation-only file
	var is_animation_only_file = scene_data.get("is_animation_only_file", false)

	# Create checkboxes for each resource type
	var create_scene_cb = CheckBox.new()
	create_scene_cb.text = "Scene (.tscn)"
	create_scene_cb.button_pressed = not is_animation_only_file
	vbox.add_child(create_scene_cb)

	var create_materials_cb = CheckBox.new()
	create_materials_cb.text = "Materials (.tres)"
	create_materials_cb.button_pressed = not is_animation_only_file
	vbox.add_child(create_materials_cb)

	var create_textures_cb = CheckBox.new()
	create_textures_cb.text = "Textures folder"
	create_textures_cb.button_pressed = not is_animation_only_file
	vbox.add_child(create_textures_cb)

	var create_animations_cb = CheckBox.new()
	create_animations_cb.text = "Animations (.tres)"
	create_animations_cb.button_pressed = not is_animation_only_file
	vbox.add_child(create_animations_cb)

	var create_animation_library_cb = CheckBox.new()
	create_animation_library_cb.text = "Animation Library (.tres)"
	create_animation_library_cb.button_pressed = not is_animation_only_file
	vbox.add_child(create_animation_library_cb)

	var create_skeleton_cb = CheckBox.new()
	create_skeleton_cb.text = "Skeleton (.tscn)"
	create_skeleton_cb.button_pressed = not is_animation_only_file
	vbox.add_child(create_skeleton_cb)

	# Add divider
	var separator = HSeparator.new()
	vbox.add_child(separator)

	# Animation Only option with browse button
	var animation_only_hbox = HBoxContainer.new()
	var animation_only_cb = CheckBox.new()
	animation_only_cb.text = "Animation Only (.tres)"
	animation_only_cb.button_pressed = is_animation_only_file
	animation_only_hbox.add_child(animation_only_cb)

	var browse_library_btn = Button.new()
	browse_library_btn.text = "Browse Animation Library"
	browse_library_btn.disabled = not is_animation_only_file
	animation_only_hbox.add_child(browse_library_btn)

	var selected_library_label = Label.new()
	selected_library_label.text = ""
	selected_library_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	selected_library_label.clip_contents = true
	animation_only_hbox.add_child(selected_library_label)

	var clear_library_btn = Button.new()
	clear_library_btn.text = "✕"
	clear_library_btn.custom_minimum_size = Vector2(30, 0)
	clear_library_btn.visible = false
	clear_library_btn.tooltip_text = "Clear selected AnimationLibrary"
	animation_only_hbox.add_child(clear_library_btn)

	vbox.add_child(animation_only_hbox)

	# Import as-is option
	var default_import_cb = CheckBox.new()
	default_import_cb.text = "Godot Default Import (no custom processing)"
	default_import_cb.button_pressed = false
	vbox.add_child(default_import_cb)

	# Directory structure (declare variables before connections)
	var dir_label = Label.new()
	dir_label.text = "\nDirectory Structure Preview:"
	dir_label.add_theme_font_size_override("font_size", 18)
	vbox.add_child(dir_label)

	var dir_path = file_path.get_base_dir()
	var base_name = _get_base_name(file_path.get_file().get_basename())

	# Get StaticBody3D data for preview
	var staticbody3d_data = scene_data.get("staticbody3d_data", [])

	# Create structure label (will be updated by _update_structure_preview)
	var structure_label = Label.new()
	structure_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	structure_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	structure_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# Wrap in ScrollContainer for long content
	var scroll_container = ScrollContainer.new()
	scroll_container.custom_minimum_size = Vector2(0, 200)
	scroll_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll_container.add_child(structure_label)
	vbox.add_child(scroll_container)

	# Collect all checkboxes for import as-is handler (including animation_only)
	var all_checkboxes_for_default = [create_scene_cb, create_materials_cb, create_textures_cb, create_animations_cb, create_animation_library_cb, create_skeleton_cb, animation_only_cb]

	# Connect Import as-is checkbox to disable/enable others and update preview
	default_import_cb.toggled.connect(func(pressed): _on_default_import_toggled(pressed, all_checkboxes_for_default))
	default_import_cb.toggled.connect(func(pressed): _update_structure_preview(scene_data, structure_label, dir_path, base_name, mesh_data, staticbody3d_data, "skinned"))

	# Connect browse library button
	browse_library_btn.pressed.connect(func(): _browse_animation_library(selected_library_label, clear_library_btn, scene_data, preview_dialog))

	# Connect clear library button
	clear_library_btn.pressed.connect(func(): _clear_selected_library(selected_library_label, clear_library_btn, scene_data))

	# Helper function to connect checkbox with common handlers for skinned mesh
	var connect_skinned_checkbox_handlers = func(checkbox: CheckBox):
		checkbox.toggled.connect(func(pressed): _on_non_anim_only_toggled(pressed, animation_only_cb))
		checkbox.toggled.connect(func(pressed): _on_non_default_import_toggled(pressed, default_import_cb))
		checkbox.toggled.connect(func(pressed): _update_structure_preview(scene_data, structure_label, dir_path, base_name, mesh_data, staticbody3d_data, "skinned"))

	# Connect Animation Only checkbox to disable others when checked, enable/disable browse button, and update preview
	var other_checkboxes = [create_scene_cb, create_materials_cb, create_textures_cb, create_animations_cb, create_animation_library_cb, create_skeleton_cb]
	animation_only_cb.toggled.connect(func(pressed): browse_library_btn.disabled = not pressed)
	animation_only_cb.toggled.connect(func(pressed): _on_anim_only_toggled(pressed, other_checkboxes))
	animation_only_cb.toggled.connect(func(pressed): _on_non_default_import_toggled(pressed, default_import_cb))
	animation_only_cb.toggled.connect(func(pressed): _update_structure_preview(scene_data, structure_label, dir_path, base_name, mesh_data, staticbody3d_data, "skinned"))

	# Connect other checkboxes to disable Animation Only and Import as-is when checked, and update preview
	for checkbox in other_checkboxes:
		connect_skinned_checkbox_handlers.call(checkbox)

	# Set initial disabled state if Animation Only is checked by default
	if is_animation_only_file:
		for checkbox in other_checkboxes:
			checkbox.disabled = true
		default_import_cb.disabled = true
		# Browse button should be enabled when Animation Only is checked
		browse_library_btn.disabled = false

	# Store checkboxes and UI elements in scene_data for later use
	scene_data["create_scene"] = create_scene_cb
	scene_data["create_materials"] = create_materials_cb
	scene_data["create_textures"] = create_textures_cb
	scene_data["create_animations"] = create_animations_cb
	scene_data["create_animation_library"] = create_animation_library_cb
	scene_data["create_skeleton"] = create_skeleton_cb
	scene_data["animation_only"] = animation_only_cb
	scene_data["default_import"] = default_import_cb
	scene_data["selected_library_path"] = ""  # Will be set by browse button
	scene_data["selected_library_label"] = selected_library_label

	# Set initial directory structure preview based on default checkbox states
	_update_structure_preview(scene_data, structure_label, dir_path, base_name, mesh_data, staticbody3d_data, "skinned")

	# Set button text and connect signals
	if is_batch and batch_files.size() > 1:
		preview_dialog.get_ok_button().text = "Confirm to Import All"
		preview_dialog.confirmed.connect(func(): _process_batch_import_skinned(scene_data))
	else:
		preview_dialog.get_ok_button().text = "Confirm to Import"
		preview_dialog.confirmed.connect(func(): _process_post_import_skinned(scene_data))
	preview_dialog.close_requested.connect(func(): _handle_import_cancellation())

	# Show the dialog
	EditorInterface.get_base_control().add_child(preview_dialog)
	preview_dialog.popup_centered()

func _process_batch_import_skinned(scene_data: Dictionary) -> void:
	"""Process batch import - apply same settings to all files"""
	var batch_files = scene_data.get("batch_files", [])
	if batch_files.is_empty():
		return

	var success_count = 0
	var error_count = 0

	# Apply settings from first file to all files
	for file_data in batch_files:
		# Copy checkbox states and library selection from first file
		file_data["create_scene"] = scene_data["create_scene"]
		file_data["create_materials"] = scene_data["create_materials"]
		file_data["create_textures"] = scene_data["create_textures"]
		file_data["create_animations"] = scene_data["create_animations"]
		file_data["create_animation_library"] = scene_data["create_animation_library"]
		file_data["create_skeleton"] = scene_data["create_skeleton"]
		file_data["animation_only"] = scene_data["animation_only"]
		file_data["default_import"] = scene_data["default_import"]
		file_data["selected_library_path"] = scene_data.get("selected_library_path", "")

		# Process with error handling
		var file_path = file_data.get("source_file", "unknown")
		var result = _process_post_import_skinned(file_data)
		if result:
			success_count += 1
		else:
			error_count += 1
			push_warning("🔧 MESH IMPORTER - Failed to process file in batch: " + file_path.get_file())

	if error_count > 0:
		push_warning("🔧 MESH IMPORTER - Batch import completed: " + str(success_count) + " succeeded, " + str(error_count) + " failed")

	_refresh_editor_filesystem()

func _process_post_import_skinned(scene_data: Dictionary) -> bool:
	"""Process the skinned mesh import"""
	var file_path = scene_data["source_file"]

	# Check if import as-is is enabled
	var default_import = scene_data.get("default_import", null)
	if default_import != null and default_import.button_pressed:
		# Import as-is: skip all processing and don't delete the file
		_refresh_editor_filesystem()
		return true

	var mesh_data = scene_data["mesh_data"]
	var base_name = _get_base_name(file_path.get_file().get_basename())

	# Get user choices from checkboxes
	var create_scene = scene_data["create_scene"].button_pressed
	var create_materials = scene_data["create_materials"].button_pressed
	var create_textures = scene_data["create_textures"].button_pressed
	var create_animations = scene_data["create_animations"].button_pressed
	var create_animation_library = scene_data["create_animation_library"].button_pressed
	var create_skeleton = scene_data["create_skeleton"].button_pressed
	var animation_only = scene_data["animation_only"].button_pressed

	if animation_only:
		_animation_only_import(scene_data)
		return true

	# Extract source path and mesh attributes from file (same as static mesh)
	var original_path = _extract_source_path(file_path)
	if original_path.is_empty():
		original_path = file_path

	var mesh_attributes = _extract_mesh_attributes(file_path)

	# Create directories based on user choices
	var dir_path = file_path.get_base_dir()
	var directories_to_create = []

	if create_textures:
		directories_to_create.append(_get_directory_name("textures"))
	if create_materials:
		directories_to_create.append(_get_directory_name("materials"))
	# Always create mesh directory for mesh files
	directories_to_create.append(_get_directory_name("mesh"))

	# Create animation directory for skinned meshes if skeleton or animations are needed
	if create_skeleton or create_animations or create_animation_library:
		directories_to_create.append(_get_directory_name("animation"))

	if directories_to_create.size() > 0:
		_create_directories(dir_path, directories_to_create)

	var anim_dir = dir_path + "/" + _get_directory_name("animation")
	var anim_subdirs = []
	# Only create skeleton directory if skeleton extraction is enabled
	if create_skeleton:
		anim_subdirs.append(_get_directory_name("skeleton"))
	# Only create animation library directory if selected
	if create_animation_library:
		anim_subdirs.append(_get_directory_name("animation_library"))

	if anim_subdirs.size() > 0:
		_create_directories(anim_dir, anim_subdirs)

	var textures_dir = dir_path + "/" + _get_directory_name("textures") if create_textures else ""
	var materials_dir = dir_path + "/" + _get_directory_name("materials") if create_materials else ""
	var mesh_dir = dir_path + "/" + _get_directory_name("mesh")

	# Extract meshes with materials and textures
	var extracted_meshes = _extract_meshes(
		mesh_data, mesh_dir, original_path, materials_dir, textures_dir, mesh_attributes, _get_mesh_prefix("skinned"), create_materials
	)

	# Save skeleton and animation data based on user choices
	var skeleton_scene = null
	var animation_library = null

	# Only create skeleton if skeleton extraction is enabled
	if create_skeleton:
		var skeleton_dir = scene_data["skeleton_dir"]
		skeleton_scene = _save_skeleton_data(scene_data["skeleton_data"], skeleton_dir)

	# Create animations based on user choices
	if create_animations or create_animation_library:
		var anim_lib_dir = scene_data["anim_lib_dir"]
		var animation_dir = scene_data["anim_dir"]
		var animation_data = scene_data["animation_data"]

		if animation_data != null:
			# Save animations normally
			if create_animations:
				_save_individual_animations(animation_data, animation_dir)

			if create_animation_library:
				animation_library = _save_animation_library(animation_data, anim_lib_dir)

	# Create a scene with skeleton, animations, and materials
	if extracted_meshes.size() > 0 and create_scene:
		var staticbody3d_data = scene_data.get("staticbody3d_data", [])
		_create_scene_skinned(file_path, base_name, extracted_meshes, skeleton_scene, animation_library, staticbody3d_data)

	var existing_files = scene_data.get("existing_files", [])
	_delete_imported_file(file_path, existing_files)

	_refresh_editor_filesystem()
	return true

func _extract_skeleton_data(scene, base_name):
	"""Extract skeleton data while scene is still valid"""
	var skeletons = _find_nodes_of_type(scene, "Skeleton3D")

	if skeletons.is_empty():
		return null

	var skeleton = skeletons[0]  # Take first skeleton
	var skeleton_name = skeleton.name
	var skeleton_prefix = _get_skeleton_prefix()
	if not skeleton_name.begins_with(skeleton_prefix):
		skeleton_name = skeleton_prefix + base_name

	# Create a duplicate of the skeleton to avoid hierarchy issues
	var skeleton_duplicate = skeleton.duplicate()
	skeleton_duplicate.name = "Skeleton3D"

	return {
		"skeleton": skeleton_duplicate,
		"name": skeleton_name
	}

func _extract_animation_data(scene, base_name):
	"""Extract animation data while scene is still valid"""
	var animation_players = _find_nodes_of_type(scene, "AnimationPlayer")

	if animation_players.is_empty():
		return null

	var player = animation_players[0]  # Take first animation player
	var anim_lib = player.get_animation_library("")

	if anim_lib == null:
		return null

	var anim_lib_name = _get_animation_library_prefix() + base_name + _get_animation_library_suffix()

	# Extract individual animations
	var animations = {}
	for animation_name in anim_lib.get_animation_list():
		var animation = anim_lib.get_animation(animation_name)
		var anim_name = base_name + "_" + animation_name
		animations[anim_name] = animation

	return {
		"library": anim_lib,
		"name": anim_lib_name,
		"animations": animations
	}

func _save_skeleton_data(skeleton_data, skeleton_dir):
	"""Save skeleton data to file"""
	if skeleton_data == null:
		return null

	var skeleton_scene = PackedScene.new()
	skeleton_scene.pack(skeleton_data.skeleton)
	var skeleton_path = skeleton_dir + "/" + skeleton_data.name + ".tscn"

	var result = ResourceSaver.save(skeleton_scene, skeleton_path)
	if result == OK:
		_update_resource_cache(skeleton_path)
		return skeleton_scene
	else:
		return null

func _add_anim_to_existing_library(library_path: String, anim_file_path: String, base_name: String) -> void:
	"""Add saved animation to an existing animation library using base_name as the animation name (for animation-only imports)"""
	if library_path.is_empty() or anim_file_path.is_empty() or base_name.is_empty():
		return

	var existing_library = load(library_path)
	if existing_library == null or not existing_library is AnimationLibrary:
		push_error("🔧 MESH IMPORTER - Failed to load existing animation library: " + library_path)
		return

	# Load the saved animation resource (it's already saved, so it will be referenced as ExtResource)
	var saved_animation = load(anim_file_path)
	if saved_animation == null:
		push_error("🔧 MESH IMPORTER - Failed to load saved animation: " + anim_file_path)
		return

	# Check if animation already exists - remove it to update
	if existing_library.has_animation(base_name):
		existing_library.remove_animation(base_name)

	# Use base_name directly as the animation name in the library
	# Since the animation is a saved resource, it will be referenced as ExtResource
	existing_library.add_animation(base_name, saved_animation)

	# Save the updated library with FLAG_CHANGE_PATH to properly handle ExtResources
	var save_result = ResourceSaver.save(existing_library, library_path, ResourceSaver.FLAG_CHANGE_PATH)
	if save_result == OK:
		_update_resource_cache(library_path)
	else:
		push_error("🔧 MESH IMPORTER - Failed to save updated animation library: " + library_path)

func _save_individual_animations(animation_data, anim_dir):
	"""Save individual animation files"""
	if animation_data == null:
		return

	# Save each animation
	for anim_name in animation_data.animations.keys():
		var animation = animation_data.animations[anim_name]
		var anim_path = anim_dir + "/" + anim_name + ".tres"
		var anim_result = ResourceSaver.save(animation, anim_path)
		if anim_result == OK:
			_update_resource_cache(anim_path)
		else:
			push_error("🔧 MESH IMPORTER - Failed to save animation: " + anim_path)

func _save_animation_library(animation_data, anim_lib_dir):
	"""Save animation library file"""
	if animation_data == null:
		return null

	var anim_lib_path = anim_lib_dir + "/" + animation_data.name + ".tres"
	var anim_lib_result = ResourceSaver.save(animation_data.library, anim_lib_path)
	if anim_lib_result == OK:
		_update_resource_cache(anim_lib_path)
		return animation_data.library
	else:
		push_error("🔧 MESH IMPORTER - Failed to save animation library: " + _get_error_description(anim_lib_result))
		return null

func _create_scene_skinned(file_path: String, base_name: String, extracted_meshes: Array, skeleton_scene, animation_library, staticbody3d_data: Array = []):
	"""Create enhanced scene with skeleton, animations, and materials"""
	var file_dir = file_path.get_base_dir()
	var tscn_name = _get_scene_name(file_path, base_name)
	var tscn_path = file_dir + "/" + tscn_name

	var scene = PackedScene.new()
	var root_node = Node3D.new()
	root_node.name = tscn_name.get_basename()

	# Add skeleton if found and skeleton extraction was enabled
	if skeleton_scene != null:
		var skeleton_instance = skeleton_scene.instantiate()
		root_node.add_child(skeleton_instance)
		skeleton_instance.owner = root_node
		_add_skinned_meshes_to_skeleton(skeleton_instance, extracted_meshes)
	else:
		# If no skeleton, add meshes directly to root node
		_add_skinned_meshes_to_root(root_node, extracted_meshes)

	# Add AnimationPlayer
	var anim_player = AnimationPlayer.new()
	anim_player.name = "AnimationPlayer"
	root_node.add_child(anim_player)
	anim_player.owner = root_node

	# Add animation library if found
	if animation_library != null:
		anim_player.add_animation_library(_get_animation_library_prefix() + base_name, animation_library)

	# Add empty AnimationTree as template
	var animation_tree = AnimationTree.new()
	animation_tree.name = "AnimationTree"
	animation_tree.anim_player = NodePath("../AnimationPlayer")
	root_node.add_child(animation_tree)
	animation_tree.owner = root_node

	# Add StaticBody3D nodes and their children
	_add_extracted_nodes_to_scene(root_node, staticbody3d_data)

	scene.pack(root_node)

	var result = ResourceSaver.save(scene, tscn_path, ResourceSaver.FLAG_CHANGE_PATH)
	if result == OK:
		_update_resource_cache(tscn_path)
	else:
		push_error("🔧 MESH IMPORTER - Failed to create enhanced skinned scene: " + _get_error_description(result))

func _add_skinned_meshes_to_skeleton(skeleton, extracted_meshes):
	"""Add the preserved skinned mesh resources to the skeleton"""
	for mesh_data in extracted_meshes:
		if not mesh_data.has("path") or not FileAccess.file_exists(mesh_data.path):
			continue

		var mesh_instance = MeshInstance3D.new()
		mesh_instance.name = mesh_data.name

		# Load the mesh from the saved .tres file
		var loaded_mesh = load(mesh_data.path)
		if loaded_mesh == null:
			continue

		mesh_instance.mesh = loaded_mesh

		# Set the skeleton reference for proper skinning
		# Since the mesh is a child of the skeleton, the skeleton is the parent
		mesh_instance.skeleton = NodePath("..")

		# Apply the skin data that was extracted earlier
		if mesh_data.has("skin_data") and mesh_data.skin_data != null:
			mesh_instance.skin = mesh_data.skin_data

		skeleton.add_child(mesh_instance)
		mesh_instance.owner = skeleton.get_owner()

func _add_skinned_meshes_to_root(root_node, extracted_meshes):
	"""Add the preserved skinned mesh resources directly to the root node (no skeleton)"""
	for mesh_data in extracted_meshes:
		if not mesh_data.has("path") or not FileAccess.file_exists(mesh_data.path):
			continue

		var mesh_instance = MeshInstance3D.new()
		mesh_instance.name = mesh_data.name

		# Load the mesh from the saved .tres file
		var loaded_mesh = load(mesh_data.path)
		if loaded_mesh == null:
			continue

		mesh_instance.mesh = loaded_mesh

		# Apply the skin data that was extracted earlier (if available)
		if mesh_data.has("skin_data") and mesh_data.skin_data != null:
			mesh_instance.skin = mesh_data.skin_data

		root_node.add_child(mesh_instance)
		mesh_instance.owner = root_node

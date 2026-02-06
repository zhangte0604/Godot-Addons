# Mesh Importer

A post-import processor that works for Static and Skinned Mesh Processing. Automatically extracts meshes, materials, skeletons, and animations from imported files with intelligent content detection and comprehensive error handling.
Supports FBX and GLB file formats with auto-detection capabilities.

## Features

### Static Mesh Processing (SM_ prefix)
- **Preview Dialog**: Shows directory structure and generated resources before import
- **Optional Material Generation**: Automatically creates materials with standard shader
- **Optional Texture Loading**: Automatically loads textures with T_ prefix and naming conventions (_D, _N, _E)
- **Mesh Attributes**: Extracts custom attributes from the import file and embeds them as metadata
- **Source Path Tracking**: Extracts original source file path and embeds as metadata
- **StaticBody3D Support**: Automatically extracts and preserves StaticBody3D nodes with children
- **Scene Generation**: Creates organized .tscn files with proper structure
- **Default Import Option**: Option to use Godot's built-in import without custom processing
- **File Cleanup**: Removes imported files after successful processing (only when confirmed)
- **Content Validation**: Detects if static mesh content matches SM_ prefix

### Skinned Mesh Processing (SKM_ prefix)
- **All Static Mesh Features**: Preview dialog, materials, textures, mesh attributes, source path tracking, StaticBody3D support, default import option, file cleanup
- **Optional Skeleton Extraction**: Choose whether to extract and save skeleton as separate .tscn file
- **Optional Animation Library**: Choose whether to extract animation library and individual animations
- **Browse Existing Animation Library**: Select an existing AnimationLibrary file to add animations to (available when Animation Only is enabled)
- **Animation-Only Mode**: Special mode for files containing only animations (no meshes)
- **Optional Scene Assembly**: Creates complete scene with AnimationPlayer and AnimationTree
- **Skin Data Preservation**: Maintains proper mesh-skeleton binding
- **Directory Organization**: Creates structured folders for meshes, animations, and skeletons
- **Content Validation**: Detects if skinned mesh content matches SKM_ prefix
- **Flexible Options**: Select exactly what you need - skeleton, animations, or both

### Smart Error Handling
- **Format Validation**: Supports FBX and GLB files with clear error messages
- **Naming Validation**: Validates filename prefixes with helpful examples (prefixes are optional)
- **Content Mismatch Detection**: Warns when file content doesn't match prefix
- **User-Friendly Dialogs**: Clear error messages with instructions and examples
- **Auto-Detection**: Automatically detects mesh type when no prefix is provided
- **Clear Error Identification**: All errors/warnings prefixed with "🔧 MESH IMPORTER - " for easy identification

## Usage

1. **Setup**: Attach this script to `Project Settings > Import Defaults > Importer: Scene > Import Script Path`

2. **File Naming**: Prefixes are optional - the script will auto-detect mesh type:
   - `SM_` for static meshes (e.g., `SM_Chair.fbx`)
   - `SKM_` for skinned meshes (e.g., `SKM_Character.fbx`)
   - No prefix: Auto-detects based on content (e.g., `Chair.fbx` or `Character.fbx`)

3. **Import**: Simply import your file - the script will automatically:
   - Validate file format (FBX and GLB supported)
   - Auto-detect mesh type if no prefix provided
   - Validate content matches prefix (skeleton detection)
   - Show preview dialog with customizable options
   - **Batch Import**: When importing multiple files at once, only one dialog appears with a list of all files. Settings apply to all files in the batch.
   - **Confirm to Import**: Click "Confirm to Import" (or "Confirm to Import All" for batches) to run custom processing
   - **Close Dialog**: Closing the dialog without confirming will keep the file and use Godot's default import (no custom processing)
   - Process accordingly (static or skinned) when confirmed
   - Generate organized directory structure with materials and textures
   - Create usable scene files with selected features

4. **Static Mesh Options**: For SM_ files, choose what to create:
   - **Scene (.tscn)**: Create the main scene file (includes StaticBody3D nodes if present)
   - **Materials (.tres)**: Generate material files with standard shader
   - **Textures folder**: Create textures directory
   - **Default Import (no custom processing)**: Use Godot's built-in import without custom extraction

5. **Skinned Mesh Options**: For SKM_ files, choose what to extract:
   - **Scene (.tscn)**: Create the main scene file (includes StaticBody3D nodes if present)
   - **Materials (.tres)**: Generate material files with standard shader
   - **Textures folder**: Create textures directory
   - **Animations (.tres)**: Extract individual animation files
   - **Animation Library (.tres)**: Create animation library
   - **Skeleton (.tscn)**: Extract skeleton as separate file
   - **Animation Only (.tres)**: Extract only animations (disables other options)
     - **Browse Library**: Button to select an existing AnimationLibrary file to add animations to
     - When a library is selected, animations are saved as individual .tres files and added to the selected library
     - Use the ✕ button to clear the selected library and save animations normally
   - **Default Import (no custom processing)**: Use Godot's built-in import without custom extraction

## Directory Structure

### Static Meshes (SM_)
```
📁 [AssetFolder]/
  📁 Mesh/
    📄 SM_[MeshName].tres (with metadata: source_path, attributes)
  📁 Materials/
    📄 M_[MaterialName].tres
  📁 Textures/
    📄 [TextureFiles]
  📄 [SceneName].tscn (includes StaticBody3D nodes if present)
```

### Enhanced Skinned Meshes (SKM_)
```
📁 [AssetFolder]/
  📁 Mesh/
    📄 SKM_[MeshName].tres (with metadata: source_path, attributes)
  📁 Materials/
    📄 M_[MaterialName].tres
  📁 Textures/
    📄 [TextureFiles]
  📁 Animation/ (optional)
    📁 AnimationLibrary/ (optional)
      📄 ANIM_Shared[BaseName]Lib.tres
    📁 Skeleton/ (optional)
      📄 SK_[BaseName].tscn
    📄 [BaseName]_[AnimationName].tres (optional)
  📄 [SceneName].tscn (includes StaticBody3D nodes if present)
```

### Animation-Only Files (SKM_ with no meshes)
```
📁 [AssetFolder]/
  📄 [BaseName].tres (single animation file)
```

## Configuration

The script uses a JSON configuration file (`config.json`) for easy customization:


### Configuration Benefits
- **Easy Customization**: Modify naming conventions, directory structure, and file formats
- **No Code Changes**: Update configuration without touching the script
- **Strict Validation**: Configuration errors are clearly reported with "🔧 MESH IMPORTER - " prefix
- **Performance**: Configuration is cached after first load
- **Required Fields**: All configuration fields are validated - missing fields will stop import with clear error messages

## Requirements

- **Godot 4.4**
- **FBX or GLB files** (other formats show clear error messages)
- **Standard shader** (`standard.gdshader`) for material generation
- **Proper naming conventions** (SM_ or SKM_ prefix, or auto-detection)

## Error Handling

The script provides comprehensive error handling with user-friendly dialogs:

### Unsupported Format Error
- Shows when non-FBX/GLB files are imported
- Displays current format vs supported formats
- Provides clear conversion instructions

### Validation Error
- Shows when filename doesn't follow naming conventions (prefixes are optional)
- Displays expected prefixes and examples
- Provides renaming instructions

### Content Mismatch Error
- Shows when file content doesn't match prefix
- Detects skeleton presence for content validation
- Provides correction guidance

## Performance Features

- **Configuration Caching**: JSON config loaded once and cached
- **Shader Caching**: Standard shader loaded once and reused
- **Optimized Validation**: Direct format checking without function overhead
- **Clean Console Output**: No debug spam, only essential information with clear "🔧 MESH IMPORTER - " prefixes
- **Efficient File Operations**: Streamlined directory creation and file handling

## Notes

- The script automatically deletes imported files after successful processing (only when you confirm the import)
- Closing the import dialog without confirming will keep the file and use Godot's default import (no custom processing)
- Both SM_ and SKM_ imports show a preview dialog for user confirmation
- **Batch Import**: Importing multiple files simultaneously shows a single dialog. All files in the batch use the same settings you choose.
- SKM_ files get ALL static mesh features PLUS optional skeleton and animation processing
- All generated resources are properly organized and ready for use
- Enhanced skinned meshes include full material and texture processing
- Content validation ensures file type matches naming convention
- Case-insensitive prefix validation (sm_ and SM_ both work)
- Automatic prefix capitalization for consistency
- Auto-detection works when no prefix is provided
- All error messages are clearly identified with "🔧 MESH IMPORTER - " prefix
- Flexible options for skinned meshes - choose exactly what you need
- Mesh files include metadata: original source path and custom attributes
- StaticBody3D nodes are automatically preserved in generated scenes
- Animation-only files are automatically detected and handled specially
- Browse existing AnimationLibrary to consolidate animations from multiple imports into a single library
- When adding to an existing library, animations are saved as .tres files and added to the library
- Files are automatically refreshed before processing to ensure they're ready

## Troubleshooting

### Common Issues
1. **"Unsupported File Format"**: Only FBX and GLB files are supported
2. **"Invalid File Name"**: Use SM_ or SKM_ prefix followed by descriptive name (prefixes are optional)
3. **"Content Mismatch"**: Ensure file content matches prefix (skeleton for SKM_, no skeleton for SM_)
4. **Missing Shader**: Ensure `standard.gdshader` exists in your project
5. **Configuration Errors**: Look for "🔧 MESH IMPORTER - " prefixed errors in the output panel

### File Naming Examples
- ✅ `SM_Chair.fbx` - Static mesh
- ✅ `SKM_Character.fbx` - Skinned mesh
- ✅ `sm_table.fbx` - Static mesh (case-insensitive)
- ✅ `Chair.fbx` - Auto-detected static mesh (no prefix)
- ✅ `Character.glb` - Auto-detected skinned mesh (GLB format)
- ❌ `SM_Character.fbx` - Static prefix but contains skeleton
- ❌ `MyMesh.obj` - Wrong format

### Texture Naming Examples
- ✅ `T_Chair_D.png` - Albedo texture
- ✅ `T_Chair_N.tga` - Normal texture
- ✅ `T_Chair_E.png` - Emissive texture
- ❌ `Chair_D.png` - Missing T_ prefix
- ❌ `T_Chair_Color.png` - Wrong suffix pattern
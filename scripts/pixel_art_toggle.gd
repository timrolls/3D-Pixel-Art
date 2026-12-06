class_name PixelArtToggle
extends Node
## Switches one test scene between the pixel-art look and the raw 3D render.
##
## Pixel art: low-res viewport, edge highlight/outline quad, pixel-snapped
## camera, and toon materials (cel bands + dithering).
## Raw: full-res viewport, no edge pass, free camera, and every toon material
## swapped for a plain StandardMaterial3D with the same colour and texture.
##
## The raw materials are built at runtime from each toon material's albedo and
## albedo_texture (one per toon material, cached), so new meshes and materials
## get a raw version automatically.
##
## The demo finds this node as %PixelArtToggle in each scene and calls
## set_pixel_art().

const TOON_SHADER := preload("res://shaders/toon.gdshader")

@export var container: SubViewportContainer
@export var camera: PixelSnapCamera
@export var edge_quad: Node3D

## Low-res pixel size used when the pixel pass is on (read from the container
## at startup; the showcase overrides it).
var pixel_scale := 2
var _raw_materials := {}       # toon ShaderMaterial -> StandardMaterial3D
var _saved_overrides := {}     # MeshInstance3D -> Array of its original overrides


func _ready() -> void:
	if container != null:
		pixel_scale = container.stretch_shrink


func set_pixel_art(on: bool) -> void:
	set_passes(on, on, on, on)


## Turn each pass on or off independently (used by the showcase to build the
## look up one pass at a time).
## cel: toon materials (cel bands + dither) instead of plain StandardMaterial3D.
## pixel: low-res viewport. snap: pixel-snapped camera. edges: edge pass.
func set_passes(cel: bool, pixel: bool, snap: bool, edges: bool) -> void:
	if container != null:
		container.stretch_shrink = pixel_scale if pixel else 1
	if edge_quad != null:
		edge_quad.visible = edges
	if camera != null:
		camera.enabled = snap
	if cel:
		_restore_toon_materials()
	else:
		_apply_raw_materials()


func _apply_raw_materials() -> void:
	if container == null:
		return
	for node in container.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null or _saved_overrides.has(mi):
			continue
		var originals := []
		var swapped := false
		for i in mi.get_surface_override_material_count():
			originals.append(mi.get_surface_override_material(i))
			var raw := _raw_for(mi.get_active_material(i))
			if raw != null:
				mi.set_surface_override_material(i, raw)
				swapped = true
		if swapped:
			_saved_overrides[mi] = originals


func _restore_toon_materials() -> void:
	for mi: MeshInstance3D in _saved_overrides:
		if not is_instance_valid(mi):
			continue
		var originals: Array = _saved_overrides[mi]
		for i in originals.size():
			mi.set_surface_override_material(i, originals[i])
	_saved_overrides.clear()


func _raw_for(material: Material) -> StandardMaterial3D:
	var toon := material as ShaderMaterial
	if toon == null or toon.shader != TOON_SHADER:
		return null
	if not _raw_materials.has(toon):
		var raw := StandardMaterial3D.new()
		var albedo = toon.get_shader_parameter(&"albedo")
		raw.albedo_color = albedo if albedo is Color else Color.WHITE
		var texture = toon.get_shader_parameter(&"albedo_texture")
		if texture is Texture2D:
			raw.albedo_texture = texture
		_raw_materials[toon] = raw
	return _raw_materials[toon]

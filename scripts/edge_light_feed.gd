class_name EdgeLightFeed
extends MeshInstance3D
## Feeds scene lights into the edge-highlight post-process so edge highlights
## and outlines react to lighting.
##
## A post-process pass gets no light data from the engine, so every frame this
## copies up to two DirectionalLight3Ds into edge_highlight.gdshader: direction
## in the camera's view space (pointing toward the light) and colour * energy.
## Hidden lights count as off. Works in every renderer, including Compatibility.
##
## The quad's material is duplicated on start so each scene's quad has its own
## light values; tweak the look in materials/edge_post.tres.

## Up to two directional lights, e.g. sun and moon.
@export var lights: Array[DirectionalLight3D] = []
## Turn light-aware edges off to compare against the flat highlight.
@export var enabled := true

var _material: ShaderMaterial


func _ready() -> void:
	var base: Material = material_override
	if base == null and mesh != null:
		base = mesh.surface_get_material(0)
	if base is ShaderMaterial:
		_material = base.duplicate()
		material_override = _material
	# After the camera has moved (PixelSnapCamera runs at 1000).
	process_priority = 1001


func _process(_delta: float) -> void:
	if _material == null:
		return
	_material.set_shader_parameter(&"light_shading_enabled", enabled)
	if not enabled:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var to_view := cam.global_basis.orthonormalized().inverse()
	var slots := [[&"light_dir_a", &"light_color_a"], [&"light_dir_b", &"light_color_b"]]
	for i in slots.size():
		var dir := Vector3.BACK
		var color := Vector3.ZERO
		if i < lights.size() and lights[i] != null and lights[i].is_visible_in_tree():
			var light := lights[i]
			# A DirectionalLight3D shines along its -Z, so +Z points at the light.
			dir = (to_view * light.global_basis.z).normalized()
			var c := light.light_color * light.light_energy
			color = Vector3(c.r, c.g, c.b)
		_material.set_shader_parameter(slots[i][0], dir)
		_material.set_shader_parameter(slots[i][1], color)

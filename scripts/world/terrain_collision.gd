extends Node3D
## Adds solid collision to the terrain model.
##
## Why a script and not the glb import settings? The terrain .glb may be
## re-exported from Blender at any time. A script that looks for the meshes at
## runtime keeps working no matter how the file is re-imported, and it is easy
## to read. The cost is a small one-off build at load time.
##
## How it works: for every MeshInstance3D under `terrain_model`, we ask the
## mesh for a "trimesh" shape (an exact copy of its triangles) and put it in a
## StaticBody3D. A trimesh is perfect for static, uneven ground.

## The instanced river_terrain.glb scene.
@export var terrain_model: Node3D


func _ready() -> void:
	if terrain_model == null:
		push_error("TerrainCollision: 'terrain_model' is not set.")
		return

	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	# Layer 1 = "terrain" (see project.godot). The group lets the bridge test
	# tell the ground apart from other things that are also on layer 1.
	body.collision_layer = Layers.TERRAIN
	body.collision_mask = 0
	body.add_to_group("terrain")
	add_child(body)

	for node: Node in terrain_model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var shape: ConcavePolygonShape3D = mesh_instance.mesh.create_trimesh_shape()
		var collider := CollisionShape3D.new()
		collider.name = "Collision_" + mesh_instance.name
		collider.shape = shape
		# Copy the mesh's position/rotation/scale relative to the body.
		collider.transform = body.global_transform.affine_inverse() * mesh_instance.global_transform
		body.add_child(collider)

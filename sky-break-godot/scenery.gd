extends RefCounted
## A finite, authored Pacific route with a continuous offshore boss arena.
## Usage: chunks = preload("res://scenery.gd").build(self)
## Call tick(chunks, stage_time); route geometry is never replaced in view.
## Each visible district is one vertex-colored architecture mesh plus water.
## Surface colors are ordinary sRGB Color hexes, with conversion handled by Godot.

const Ocean := preload("res://mr/ocean.gd")
const Ambient := preload("res://mr/ambient.gd")
static func build(parent: Node3D) -> Array[Node3D]:
	# A finite authored route: geometry moves into view, never swaps beneath the camera.
	var dawn: Script = load("res://mr/coast.gd")
	var chunks: Array[Node3D] = []
	var surfaces := {} # Material clocks and flight-shadow bindings are per stage.
	var districts := [2,2,2,1,3,1,0,0,0,4,5,5,6,6,6,6]
	for index in range(districts.size()):
		var district: int=districts[index]
		var root := Node3D.new()
		root.name="Route_%02d"%index
		root.set_meta("route_index",index)
		root.set_meta("district",district)
		root.set_meta("home_z",9.0-index*18.0)
		root.position.z=9.0-index*18.0
		dawn.populate(root, index, district, surfaces)
		parent.add_child(root)
		chunks.append(root)
	Ambient.install(chunks)
	tick(chunks,0)
	return chunks

static func tick(chunks: Array[Node3D], stage_time: float) -> void:
	# Decelerate over the warning, settling into one persistent offshore boss arena.
	var travel:=maxf(0,stage_time)
	if travel>78.0: travel=78.0+4.0*(1.0-exp(-(travel-78.0)/4.0))
	for chunk in chunks:
		chunk.position.z=float(chunk.get_meta("home_z",0.0))+travel*2.75
		if chunk.has_meta(&"dawn_ocean"):
			# A top-level sea stays put while the first piece of land scrolls away.
			Ocean.tick(chunk, travel * 2.75, stage_time)
		else:
			chunk.visible=chunk.position.z>=-34.0 and chunk.position.z<=34.0
		if chunk.visible and chunk.has_meta(&"dawn_land"):
			chunk.get_meta(&"dawn_land").set_shader_parameter(&"elapsed", stage_time)
	Ambient.tick(chunks, stage_time)

class Batch:
	var surface := SurfaceTool.new()
	func _init() -> void:
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)

	func triangle(a: Vector3, b: Vector3, c: Vector3, color: Color, facing: Vector3 = Vector3.ZERO) -> void:
		var normal := (b-a).cross(c-a)
		if normal.length_squared()<.0000000001: return
		if facing!=Vector3.ZERO and normal.dot(facing)<0:
			var swap := b
			b=c
			c=swap
			normal=-normal
		normal=normal.normalized()
		for point in [a,c,b]:
			surface.set_normal(normal)
			surface.set_color(color)
			surface.add_vertex(point)

	func quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,color: Color,facing: Vector3=Vector3.ZERO) -> void:
		triangle(a,b,c,color,facing)
		triangle(a,c,d,color,facing)

	func box(center: Vector3,size: Vector3,color: Color) -> void:
		var half := size*.5
		var points: Array[Vector3] = []
		for z in [-1.0,1.0]:
			for y in [-1.0,1.0]:
				for x in [-1.0,1.0]: points.append(center+Vector3(x*half.x,y*half.y,z*half.z))
		for face in [[0,1,3,2],[4,6,7,5],[0,4,5,1],[2,3,7,6],[0,2,6,4],[1,5,7,3]]:
			var a: Vector3=points[face[0]]
			var q: Vector3=points[face[1]]
			var c: Vector3=points[face[2]]
			var d: Vector3=points[face[3]]
			quad(a,q,c,d,color,(a+q+c+d)*.25-center)

	func finish(is_water: bool) -> ArrayMesh:
		var material:=StandardMaterial3D.new()
		material.albedo_color=Color.WHITE
		material.vertex_color_use_as_albedo=true
		material.vertex_color_is_srgb=true
		material.roughness=.68 if is_water else .82
		material.metallic=.02 if is_water else 0.0
		surface.set_material(material)
		surface.index()
		return surface.commit()

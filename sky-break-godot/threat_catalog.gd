extends RefCounted
const TYPES := 9
const CAPACITY := 768
const CATALOG_TYPES := {"SB-B001":0,"SB-B002":1,"SB-B003":2,"SB-B004":3,"SB-B005":4,"SB-B006":5,"SB-B007":6,"SB-B008":7,"SB-B009":8}
const COLORS := [Color("ff526a"),Color("ff48b0"),Color("bf81ff"),Color("ff7898"),Color("ff6284"),Color("e95096"),Color("ff739b"),Color("bc83f4"),Color("f66ca8")]

static func rotation_for_velocity(direction: Vector2) -> float:
	# Image front is -Y, but QuadMesh UV v=0 maps to local +Y in CanvasItem.
	# Its rendered front is therefore +Y. Preserve that UV flip when rotating
	# onto velocity; a texture-only -Y calculation would reverse every arrow.
	return direction.angle()-PI*.5

static func _catalog_polygon(kind: int) -> PackedVector2Array:
	var points:=PackedVector2Array()
	match kind:
		4:points=PackedVector2Array([Vector2(3.25,0),Vector2(1.60,.97),Vector2(0,1.36),Vector2(-1.62,.97),Vector2(-3.25,0),Vector2(-1.62,-.97),Vector2(0,-1.36),Vector2(1.60,-.97)])
		5:
			for i in range(24):
				var angle: float=TAU*i/24.0
				points.append(Vector2(cos(angle),sin(angle))*(1.86+.22*cos(angle*4.0)))
		6:points=PackedVector2Array([Vector2(-2.2,-1.30),Vector2(.95,-1.30),Vector2(1.76,-.96),Vector2(2.15,-.50),Vector2(2.28,0),Vector2(2.15,.50),Vector2(1.76,.96),Vector2(.95,1.30),Vector2(-2.2,1.30)])
		7:
			for i in range(6):points.append(Vector2(cos(TAU*i/6.0),sin(TAU*i/6.0))*1.86)
		8:points=PackedVector2Array([Vector2(2.85,0),Vector2(-1.55,2.10),Vector2(-.96,.94),Vector2(-2,.62),Vector2(-2,-.62),Vector2(-.96,-.94),Vector2(-1.55,-2.10)])
	# The atlas's long axis is -Y, matching the native batch's rotation.
	for i in range(points.size()):points[i]=Vector2(points[i].y,-points[i].x)*6.0
	return points

static func _polygon_distance(point: Vector2,points: PackedVector2Array) -> float:
	var distance:=INF
	for i in range(points.size()):distance=minf(distance,point.distance_to(Geometry2D.get_closest_point_to_segment(point,points[i],points[(i+1)%points.size()])))
	if Geometry2D.is_point_in_polygon(point,points):distance=-distance
	# Pre-baked dark perimeter + solid central collision core, no ring holes.
	return minf(distance-1.4,point.length()-6.18)

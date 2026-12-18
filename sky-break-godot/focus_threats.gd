extends RefCounted
## A stronger close-up must not conceal an approaching hazard at the crop edge.
## Sixteen reusable angular bins, no scene nodes, particle or material creation.
const FIELD := Rect2(12,119,516,786)
const BIN_COUNT := 16
const LOOKAHEAD_REAL := 2.0
const CAUTION_RADIUS := 1.35
var markers: Array[Dictionary] = []

func _init() -> void:
	for i in range(BIN_COUNT):
		markers.append({"active":false,"point":Vector2.ZERO,"direction":Vector2.ZERO,"urgency":0.0,"distance":INF})

func refresh(game) -> int:
	for marker in markers: marker.active=false; marker.distance=INF
	if game.state!=game.State.PLAYING or (game.graze_focus.strength<=.015 and game.gameplay_view.mode!=game.GameplayView.SHOULDER): return 0
	var hero: Vector2=game.screen_pos(game.player_pos)
	var world_scale: float=lerpf(1.0,.25,game.graze_focus.strength)
	var count:=0
	for bullet in game.bullets:
		var behind: bool=game.camera.is_position_behind(Vector3(bullet.pos.x,1.25,bullet.pos.y))
		var point: Vector2=game.screen_pos(bullet.pos)
		if not behind and FIELD.has_point(point): continue
		var relative: Vector2=bullet.pos-game.player_pos
		var velocity: Vector2=bullet.vel
		var speed_squared: float=velocity.length_squared()
		if speed_squared<.01: continue
		var closest_world_seconds: float=maxf(0.0,-relative.dot(velocity)/speed_squared)
		var near_distance: float=(relative+velocity*closest_world_seconds).length()
		# Curving bullets are shown by conservative reach distance as well.
		var curved: bool=absf(float(bullet.get("curve",0)))>.01
		var reach: float=velocity.length()*world_scale*LOOKAHEAD_REAL+CAUTION_RADIUS
		if relative.length()>reach or (not curved and (relative.dot(velocity)>=0 or near_distance>CAUTION_RADIUS)): continue
		var direction: Vector2=(point-hero).normalized()
		if behind:
			# Never mirror a behind-camera incoming bullet toward the top edge.
			var local: Vector3=game.camera.global_transform.affine_inverse()*Vector3(bullet.pos.x,1.25,bullet.pos.y)
			direction=Vector2(local.x,maxf(1.0,local.z)).normalized()
		var bin_index: int=posmod(int(floor((direction.angle()+PI)/TAU*BIN_COUNT)),BIN_COUNT)
		var marker: Dictionary=markers[bin_index]
		if relative.length_squared()>=float(marker.distance): continue
		var t:=INF
		if direction.x>0: t=minf(t,(FIELD.end.x-hero.x)/direction.x)
		elif direction.x<0: t=minf(t,(FIELD.position.x-hero.x)/direction.x)
		if direction.y>0: t=minf(t,(FIELD.end.y-hero.y)/direction.y)
		elif direction.y<0: t=minf(t,(FIELD.position.y-hero.y)/direction.y)
		if not marker.active: count+=1
		marker.active=true
		marker.point=hero+direction*maxf(0,t)
		marker.direction=direction
		marker.distance=relative.length_squared()
		marker.urgency=1.0-clampf(closest_world_seconds/world_scale/LOOKAHEAD_REAL,0,1)
	return count

func draw(canvas: CanvasItem, game) -> void:
	refresh(game)
	for marker in markers:
		if not marker.active: continue
		var point: Vector2=marker.point
		var direction: Vector2=marker.direction
		var normal:=direction.orthogonal()
		var rear:=point-direction*11.0
		var color:=Color(1.0,.28,.53,.65+.3*float(marker.urgency))
		canvas.draw_line(point,rear+normal*4.8,Color(.09,.01,.05,.92),5.5,true)
		canvas.draw_line(point,rear-normal*4.8,Color(.09,.01,.05,.92),5.5,true)
		canvas.draw_line(point,rear+normal*4.8,color,2.3,true)
		canvas.draw_line(point,rear-normal*4.8,color,2.3,true)

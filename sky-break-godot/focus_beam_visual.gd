extends RefCounted
## V44 presentation only. Three tiny cached textures + fixed draw buffers; no
## scene nodes, particles, shader, viewport, TIME clock, or gameplay mutation.
## Drawn at the original HUD slot, before hostile bullets and the hit marker.
const BODY_WIDTH := 4.4
const GLOW_WIDTH := 7.2
const CORE_WIDTH := 1.65
const FLOW_COUNT := 7
const MUZZLE_SPARKS := 6
const IMPACT_SPARKS := 10
const CORD_POINTS := 25
const CYAN := Color("59e6ff")
const BLUE := Color("287eff")
const ICE := Color("f2ffff")
const GOLD := Color("ffd983")
const ORANGE := Color("ff9a42")
const CLEAR := Color(1,1,1,0)
var beam_texture: ImageTexture
var glow_texture: ImageTexture
var flame_texture: ImageTexture
var quad := PackedVector2Array()
var uv := PackedVector2Array([Vector2(0,0),Vector2(1,0),Vector2(1,1),Vector2(0,1)])
var colors := PackedColorArray()
var cord := PackedVector2Array()
var draw_commands := 0
var active_visual := false
var last_body_width := 0.0
var last_glow_width := 0.0

func _init() -> void:
	quad.resize(4);colors.resize(4);cord.resize(CORD_POINTS)
	beam_texture=_texture(0,64,64)
	glow_texture=_texture(1,64,64)
	flame_texture=_texture(2,64,96)

func _texture(kind: int, width: int, height: int) -> ImageTexture:
	# CPU rasterization runs once at construction (56 KiB RGBA in total).
	# Only analytic falloffs; no external asset, readback, or frame-time upload.
	var image:=Image.create(width,height,false,Image.FORMAT_RGBA8)
	for y in range(height):
		var v: float=(float(y)+.5)/height
		for x in range(width):
			var u: float=(float(x)+.5)/width
			var d: float=absf(u*2.0-1.0)
			var pixel:=CLEAR
			if kind==0:
				var edge: float=1.0-smoothstep(.70,1.0,d)
				var body: float=1.0-smoothstep(.08,.72,d)
				pixel=BLUE.lerp(CYAN,body)
				pixel=pixel.lerp(ICE,1.0-smoothstep(.06,.40,d))
				pixel.a=edge*(.54+.42*body)
			elif kind==1:
				var radius: float=Vector2(u*2.0-1.0,v*2.0-1.0).length()
				pixel=Color.WHITE
				pixel.a=pow(maxf(0.0,1.0-radius),2.2)
			else:
				# A curved, feathered flame tip. Stretch/rotation gives both
				# small streaming wisps and the contained muzzle fire crown.
				var center: float=.055*sin(v*9.0)+.028*sin(v*19.0)
				var radius: float=.08+.36*pow(sin(v*PI),.72)*(1.0-.42*v)
				var cross: float=absf(u-.5-center)/maxf(radius,.01)
				pixel=Color.WHITE
				pixel.a=pow(maxf(0.0,1.0-cross),1.35)*pow(sin(v*PI),.5)
			image.set_pixel(x,y,pixel)
	return ImageTexture.create_from_image(image)

func clear() -> void:
	active_visual=false;draw_commands=0;last_body_width=0.0;last_glow_width=0.0

func _ribbon(canvas, start: Vector2, finish: Vector2, width: float, texture: Texture2D, tint: Color) -> void:
	var axis: Vector2=(finish-start).normalized()
	if start.distance_squared_to(finish)<.01: axis=Vector2.UP
	var side:=Vector2(-axis.y,axis.x)*width*.5
	quad[0]=start-side;quad[1]=start+side;quad[2]=finish+side;quad[3]=finish-side
	colors.fill(tint)
	canvas.draw_polygon(quad,colors,uv,texture)
	draw_commands+=1

func _glow(canvas, center: Vector2, axis: Vector2, width: float, length: float, tint: Color) -> void:
	_ribbon(canvas,center-axis*length*.5,center+axis*length*.5,width,glow_texture,tint)

func draw(canvas, game, beam) -> void:
	clear()
	if not beam.active or not beam.eligible(game): return
	active_visual=true
	var start: Vector2=game.screen_pos(beam.origin,1.25)
	var finish: Vector2=game.screen_pos(beam.endpoint,float(beam.contact.height))
	var length: float=start.distance_to(finish)
	var axis: Vector2=(finish-start)/length if length>.01 else Vector2.UP
	var side:=Vector2(-axis.y,axis.x)
	var half: float=maxf(7.0,game.screen_pos(beam.origin+Vector2(beam.HALF_WIDTH,0),1.25).distance_to(start))
	var age: float=beam.age
	# Narrow bright center + broad translucent blue envelope. Geometry never
	# feeds the collision radius. Small breathing modulation is not a strobe.
	var breathe: float=1.0+.035*sin(age*TAU*4.0)
	var body: float=half*BODY_WIDTH*breathe
	last_body_width=body;last_glow_width=half*GLOW_WIDTH
	_ribbon(canvas,start-axis*half*.4,finish+axis*half*.3,half*GLOW_WIDTH,beam_texture,Color(BLUE,.13))
	_ribbon(canvas,start,finish,body,beam_texture,Color.WHITE)
	_ribbon(canvas,start,finish,half*CORE_WIDTH,beam_texture,Color(ICE,.87))
	# Two slender energy filaments twist along the body, with no extra layers
	# outside the glow envelope. Reuse the same 25-point buffer for both.
	for strand in range(2):
		for point in range(CORD_POINTS):
			var t: float=float(point)/(CORD_POINTS-1)
			var offset: float=sin(t*TAU*2.2-age*11.0+strand*PI)*body*.29
			cord[point]=start.lerp(finish,t)+side*offset
		canvas.draw_polyline(cord,Color(CYAN,.64) if strand==0 else Color(ICE,.47),1.6,true)
		draw_commands+=1
	# Seven individually phased wisps move toward the real nearest contact.
	# They are short streaks within the energy column, never flying bullets.
	for i in range(FLOW_COUNT):
		var phase: float=fposmod(float(i)/FLOW_COUNT+age*1.75,1.0)
		var pos: Vector2=start.lerp(finish,phase)
		var lane: float=sin(float(i)*2.4+age*2.3)*body*.24
		var tail: float=minf(length*phase,half*(3.2+float(i%3)))
		_ribbon(canvas,pos-axis*tail+side*lane,pos+side*lane,half*(.52+float(i%2)*.20),flame_texture,Color(ICE,.68))
	# Compact hot engine/muzzle corona. Gold is confined to the source and
	# contact, so the beam remains distinct from hostile red/orange lasers.
	_glow(canvas,start,axis,half*6.2,half*6.2,Color(CYAN,.67))
	_glow(canvas,start,axis,half*4.0,half*3.9,Color(GOLD,.68))
	for petal in range(4):
		var lean: float=(float(petal)-1.5)*.31
		var direction: Vector2=(axis+side*lean).normalized()
		var flame_length: float=half*(3.5+.6*sin(age*21.0+petal*1.7))
		_ribbon(canvas,start-axis*half*.5+side*lean*half,start+direction*flame_length,half*2.0,flame_texture,Color(GOLD if petal%2==0 else CYAN,.9))
	_glow(canvas,start,axis,half*2.8,half*2.8,Color(ICE,1.0))
	_ribbon(canvas,start-side*half*3.1,start+side*half*3.1,half*.6,flame_texture,Color(ICE,.9))
	for i in range(MUZZLE_SPARKS):
		var phase: float=fposmod(age*2.4+float(i)*.163,1.0)
		var sign: float=-1.0 if i%2==0 else 1.0
		var direction: Vector2=(axis*(.5+float(i%3)*.3)+side*sign*.75).normalized()
		var pos: Vector2=start+direction*half*(1.1+phase*3.7)
		_ribbon(canvas,pos-direction*half*.75,pos,half*.23,flame_texture,Color(GOLD,(1.0-phase)*.86))
	if str(beam.contact.kind).is_empty(): return
	var flare: float=half*(2.6+.1*sin(age*19.0))
	_glow(canvas,finish,axis,flare*3.4,flare*3.4,Color(CYAN,.58))
	_glow(canvas,finish,axis,flare*2.1,flare*1.85,Color(GOLD,.95))
	_glow(canvas,finish,axis,flare*1.3,flare*1.3,Color(ICE,1.0))
	# Constant analytic particle budget; no retained target or particle node.
	for i in range(IMPACT_SPARKS):
		var phase: float=fposmod(age*3.0+float(i)*.137,1.0)
		var angle: float=TAU*float(i)/IMPACT_SPARKS+.20*sin(float(i)*2.4)
		var direction:=Vector2.from_angle(angle)
		var pos: Vector2=finish+direction*(flare*.32+phase*half*4.2)
		var spark_length: float=half*(.8+(1.0-phase)*1.4)
		_ribbon(canvas,pos-direction*spark_length,pos,half*.38,flame_texture,Color(CYAN if i%2==0 else GOLD,(1.0-phase)*.95))
	_ribbon(canvas,finish-side*flare*1.25,finish+side*flare*1.25,half*.55,flame_texture,Color(ICE,.97))

func diagnostics() -> Dictionary:
	return {"active":active_visual,"draw_commands":draw_commands,"body_width":last_body_width,"glow_width":last_glow_width,"textures":3,"texture_bytes":57344,"nodes":0,"shader_passes":0,"flow_wisps":FLOW_COUNT,"muzzle_sparks":MUZZLE_SPARKS,"impact_sparks":IMPACT_SPARKS}

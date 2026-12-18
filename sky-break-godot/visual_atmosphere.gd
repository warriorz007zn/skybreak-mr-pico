extends RefCounted
## Presentation only. This module never reads or writes combat state.

static func configure(environment: Environment, gallery: bool=false) -> void:
	environment.tonemap_mode=Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure=1.10 if gallery else 1.06
	environment.tonemap_white=6.0
	# Compatibility implements its own screen-composite glow; no unsupported
	# Forward+ glow levels, strength, blend mode or glow-map settings are used.
	environment.glow_enabled=gallery # Gameplay uses only bounded enemy-laser glow.
	environment.glow_intensity=.25 if gallery else .16
	environment.glow_bloom=.025 if gallery else .012
	environment.glow_hdr_threshold=1.35
	environment.glow_hdr_scale=1.25
	# Godot 4.6 Compatibility exposes radius/intensity for simplified SSAO.
	environment.ssao_enabled=gallery
	environment.ssao_radius=.38
	environment.ssao_intensity=.65 if gallery else .48
	environment.ambient_light_energy=.42 if gallery else .34
	environment.ambient_light_color=Color("a9c7e8")

static func apply_stage(parent:Node3D) -> void:
	var environments: Array[Environment]=[]
	var key: DirectionalLight3D
	for child in parent.get_children():
		if child is WorldEnvironment:environments.append(child.environment)
		if child is DirectionalLight3D and child.name!="AtmosphereFill":key=child
	for environment in environments:
		configure(environment)
		environment.ambient_light_color=Color("abcce9")
		environment.ambient_light_energy=.34
		# Perspective depth fog is deliberately restrained: long-range structures
		# soften, while aircraft and all collision markers keep their contrast.
		environment.fog_enabled=true
		environment.fog_light_color=Color("89a9bb")
		environment.fog_light_energy=.45
		environment.fog_density=.0015
		environment.fog_sky_affect=0.0
	if key!=null:
		key.rotation_degrees=Vector3(-48,-34,0)
		key.light_color=Color("fff0d5")
		key.light_energy=1.04
		key.light_specular = 1.0
		key.shadow_enabled=not ("mr_quality" in parent) or parent.get("mr_quality")==1
		key.directional_shadow_mode=DirectionalLight3D.SHADOW_ORTHOGONAL
		key.directional_shadow_max_distance=42.0
		key.shadow_bias=.035
		key.shadow_normal_bias=.8
	var fill:=parent.get_node_or_null("AtmosphereFill") as DirectionalLight3D
	if fill==null:
		fill=DirectionalLight3D.new()
		fill.name="AtmosphereFill"
		fill.rotation_degrees=Vector3(-35,145,0)
		fill.shadow_enabled=false
		parent.add_child(fill)
	fill.light_color=Color("8cbce6")
	fill.light_energy=.12

	# A low side light picks out the original facets against the runway.
	# Balance the separate shadow pass on GLES without touching any paint.
	if key != null and "mr_quality" in parent:
		# Same broad morning key as the architecture bake and the moving silhouettes.
		key.basis = Basis.looking_at(-Vector3(-.72, .64, -.40).normalized(), Vector3.UP)
		key.light_energy = 0.57 if key.shadow_enabled else 2.28
		# A broad disk diffuses the highlight from the enamel during banks.
		# Preserve the sky reflection and side light on the glass and alloys.
		key.light_specular = 0.32
		fill.rotation_degrees = Vector3(-27, 55, 0)
		fill.light_energy = 0.27 if key.shadow_enabled else 0.45

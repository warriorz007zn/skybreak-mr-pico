extends RefCounted
## Data-only inverse of Godot 4.6.3 GLES scene.glsl / tonemap_inc.glsl.
## Spatial ALBEDO is passed through a non-invertible-at-low-input approximation
## even when unshaded. Precompensate BEFORE that conversion, never widen depth
## tolerances to hide corrupted bytes. GPU all-256-code verification is mandatory.
static var _table := PackedVector4Array()
static func output_curve(value:float)->float:
 var linear:=value*(value*(value*.305306011+.682171111)+.012522878)
 return maxf(1.055*pow(linear,.416666667)-.055,0.0)
static func table()->PackedVector4Array:
 if not _table.is_empty():return _table
 for group in range(64):
  var entry:=Vector4.ZERO
  for component in range(4):
   var code:=group*4+component
   var low:=0.0;var high:=1.0;var wanted:=float(code)/255.0
   for iteration in range(48):
    var middle:float=(low+high)*.5
    if output_curve(middle)<wanted:low=middle
    else:high=middle
   entry[component]=0.0 if code==0 else (low+high)*.5
  _table.append(entry)
 return _table
static func apply(material:ShaderMaterial)->void:
 material.set_shader_parameter("byte_encoding",table())
static func data_environment()->Environment:
 var environment:=Environment.new()
 environment.background_mode=Environment.BG_COLOR
 environment.background_color=Color.BLACK
 environment.ambient_light_source=Environment.AMBIENT_SOURCE_DISABLED
 environment.tonemap_mode=Environment.TONE_MAPPER_LINEAR
 environment.tonemap_exposure=1.0
 environment.adjustment_enabled=false
 environment.glow_enabled=false
 environment.ssao_enabled=false
 return environment

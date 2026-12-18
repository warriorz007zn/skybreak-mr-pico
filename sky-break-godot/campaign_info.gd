extends RefCounted
## Authoritative UI metadata: real silhouettes, fictional arcade capabilities.
const STAGES := [
 {"name":"破晓海岸","code":"PACIFIC DAWN","boss":"tu160","boss_code":"TU-160","boss_name":"白天鹅","forms":["掠空形态","裂翼形态","机甲形态"],"shifts":["WING SHIFT","MECHA AWAKEN"],"warning":"超重型轰炸机 · 隐藏机甲核心","color":Color("63e4ed")},
]
const NAMES := {"mig29":"MiG-29","mirage2000":"Mirage 2000","f14":"F-14","su25":"Su-25","t72":"T-72","s300":"S-300","ah1z":"AH-1Z","ka52":"Ka-52"}
static func stage(_index: int=0) -> Dictionary:
 return STAGES[0]
static func fighter(kind: String) -> bool:
 return kind in ["mig29","mirage2000","f14"]
static func heavy(kind: String) -> bool:
 return kind in ["su25","ah1z","ka52"]
static func ground(kind: String) -> bool:
 return kind in ["t72","s300"]

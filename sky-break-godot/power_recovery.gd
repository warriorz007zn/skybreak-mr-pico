extends RefCounted
## Visible, finite recovery opportunities. Never modifies lives, damage, HP or
## protection. All power still requires the player to collect an on-screen item.
const MAX_DROPS := 6
const RECOVERY_LIFETIME := 24.0
const RECOVERY_MAGNET_RADIUS := 2.5
const RECOVERY_MAGNET_SPEED := 8.6
const MIN_RECOVERY_POWER := 3

static func recovery_position(game, index: int, count: int) -> Vector2:
	var offset: float=(float(index)-float(count-1)*0.5)*0.58
	return Vector2(clampf(game.player_pos.x+offset,-game.HALF_WIDTH+0.5,game.HALF_WIDTH-0.5),clampf(game.player_pos.y-1.55-float(index%2)*0.22,game.PLAYER_MIN_Z+0.6,game.PLAYER_MAX_Z-1.0))

static func spawn(game, pos: Vector2, salvage: bool = false) -> void:
	if game.drops.size()>=MAX_DROPS:return
	game.drops.append({"pos":pos,"base_x":pos.x,"age":0.0,"salvage":salvage})

static func after_death(game, lost_power: int) -> void:
	if game.lives<=0:return
	# A new death replaces its earlier recovery opportunity, rather than
	# stacking a fresh stream of supplies. No recovered item pays score.
	var previous_ceiling: int=lost_power
	for i in range(game.drops.size()-1,-1,-1):
		if bool(game.drops[i].get("recovery",false)):
			# Preserve the still-live recovery target through a repeated death,
			# rather than shrinking P5 -> P3 before it could be reclaimed.
			previous_ceiling=maxi(previous_ceiling,int(game.drops[i].get("recovery_ceiling",lost_power)))
			game.drops.remove_at(i)
	var ceiling: int=clampi(maxi(MIN_RECOVERY_POWER,previous_ceiling),1,game.max_power())
	var count: int=maxi(0,ceiling-game.power)
	while game.drops.size()+count>MAX_DROPS:game.drops.pop_front()
	for i in range(count):
		var pos:=recovery_position(game,i,count)
		game.drops.append({"pos":pos,"base_x":pos.x,"age":0.0,"salvage":true,"recovery":true,"recovery_ceiling":ceiling,"magnet":false})

static func boss_entry(game) -> void:
	# Do not delete an earned pickup at the ordinary-wave -> Boss boundary.
	# A single bounded entry offer keeps the old minimum-P3 fallback, accounting
	# for still-live pickups so a transition cannot duplicate the opportunity.
	var missing: int=maxi(0,MIN_RECOVERY_POWER-game.power-game.drops.size())
	for i in range(missing):
		spawn(game,game.player_pos+Vector2((i-.5)*.8,-1.5-i*.2),true)

static func tick(game, dt: float) -> void:
	if dt<=0.0 or not is_finite(dt):return
	var cap: int=game.max_power()
	for i in range(game.drops.size()-1,-1,-1):
		var p: Dictionary=game.drops[i]
		var recovery: bool=bool(p.get("recovery",false))
		var paused_window: bool=recovery and (game.respawn>0.0 or game.warning_timer>0.0 or game.boss_transform>0.0)
		if not paused_window:p.age+=dt
		if recovery:
			# Slow in-bounds drift gives an observable recovery window even at the
			# top, bottom and side edges. Only visual bobbing occurs during respawn.
			if not paused_window:p.pos.y=minf(game.PLAYER_MAX_Z-0.6,p.pos.y+dt*0.18)
			if game.respawn<=0.0 and p.pos.distance_to(game.player_pos)<RECOVERY_MAGNET_RADIUS:p.magnet=true
			if bool(p.get("magnet",false)) and game.respawn<=0.0:
				p.pos=p.pos.move_toward(game.player_pos,dt*RECOVERY_MAGNET_SPEED);p.base_x=p.pos.x
			else:p.pos.x=clampf(p.base_x+sin(p.age*1.7)*.16,-game.HALF_WIDTH+.35,game.HALF_WIDTH-.35)
		else:
			p.pos.y+=dt
			if p.pos.distance_to(game.player_pos)<2.1 and game.respawn<=0.0:
				p.pos=p.pos.move_toward(game.player_pos,dt*3.8);p.base_x=p.pos.x
			else:p.pos.x=clampf(p.base_x+sin(p.age*1.7)*.22,-4.8,4.8)
		if p.pos.distance_to(game.player_pos)<.64 and game.respawn<=0.0:
			var ceiling: int=mini(cap,int(p.get("recovery_ceiling",cap)))
			if game.power>=ceiling:
				if not recovery:
					game.rewards.award_bonus(game,500)
					if game.toast.begins_with("满载火力"):game.toast_timer=0.0
			else:
				game.power=mini(ceiling,game.power+1)
				if not recovery:game.score+=300 if game.power<cap else 500
				game.toast=("火力回收  /  LEVEL "+str(game.power)) if recovery else ("火力提升  /  LEVEL "+str(game.power) if game.power<cap else "满载火力  /  OVERDRIVE")
				game.toast_timer=2.0;game.sfx("powerup",-5)
				game.rings.append({"pos":game.player_pos,"age":0.0,"max":.6,"scale":1.8,"color":Color("71fff0")})
			game.drops.remove_at(i)
		elif recovery and p.age>RECOVERY_LIFETIME:
			# One visible re-offer, independent of killing another strong enemy.

			if not bool(p.get("recovery_retry",false)) and game.power<mini(cap,int(p.get("recovery_ceiling",cap))):
				p.pos=recovery_position(game,i,game.drops.size())
				p.base_x=p.pos.x;p.age=0.0;p.magnet=false;p.recovery_retry=true
				game.toast="火力回收  /  最后补给机会";game.toast_timer=2.0
			else:game.drops.remove_at(i)
		elif not recovery and (p.pos.y>11.5 or p.age>18.0):game.drops.remove_at(i)

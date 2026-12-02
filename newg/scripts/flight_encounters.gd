extends RefCounted
## Contacts occupy fixed coordinates in their birth sector. Reading the chart
## only projects known contacts; only the simulation can discover or settle one.

const Trace = preload("res://scripts/dev_activity.gd")
const Workshop = preload("res://scripts/dock_workshop.gd")
const PICKUP_RANGE := 1.1
const STORM_CORE := 0.8
const STORM_RADIO_REACH := 2.25
const CACHE_PARTS := 4
const SHIELD_POWER := 2.0
const STORM_POWER := 8.0
const KINDS := ["cache", "storm"]
const TITLES := {"cache":"失联货箱", "storm":"带电尘暴"}

static func valid(saved: Variant) -> bool:
	if not saved is Dictionary: return false
	for key in saved:
		if not key is String or not saved[key] is String: return false
		var pieces: PackedStringArray = key.split("/")
		if pieces.size() != 2 or pieces[1] not in KINDS: return false
		var xy := pieces[0].split(",")
		if xy.size() != 2 or not xy[0].is_valid_int() or not xy[1].is_valid_int(): return false
		if pieces[0] != "%d,%d" % [int(xy[0]),int(xy[1])]: return false
		var allowed := ["seen","recovered"] if pieces[1] == "cache" else ["seen","shielded","crossed","avoided"]
		if saved[key] not in allowed: return false
	return true

static func sensor_range(ship: Dictionary) -> float:
	var powered := {}
	for room in ship.get("rooms",[]):
		if room.get("powered",false):
			for uid in room.modules: powered[int(uid)] = true
	var stations := 0
	for item in ship.get("modules",[]):
		if item.id != "nav" or item.broken or item.has("site") or not powered.has(int(item.uid)): continue
		if ship.get("hauls",{}).get(str(int(item.uid)),{}).get("leg","") == "carry": continue
		stations += 1
	return 1.25 + 0.8 * mini(stations,4)

static func layout(seed_value: int, sector: String, origin: Vector2, planet: Vector2) -> Dictionary:
	# Mix the seed without advancing the universe RNG used by surface events.
	var signature := ("%d/%s/flight-contacts" % [seed_value,sector]).hash()
	var side := 1.0 if signature % 2 == 0 else -1.0
	var normal := origin.direction_to(planet).orthogonal() * side
	var spread := float((signature >> 3) % 101) / 100.0
	var cache := origin.lerp(planet,0.36 + spread * 0.08) + normal * (0.35 + spread * 0.32)
	var storm := origin.lerp(planet,0.65 + spread * 0.11) - normal * (0.12 + spread * 0.24)
	return {"cache":cache.clamp(Vector2.ZERO,Vector2(31,19)), "storm":storm.clamp(Vector2.ZERO,Vector2(31,19))}

static func trace_change(event: String, id: String, point: Vector2, values: Dictionary) -> void:
	var info := {"contact":id, "x":point.x, "y":point.y}
	info.merge(values)
	Trace.event(event,info)

static func scan(nav: Dictionary, seed_value: int, sector: String, origin: Vector2, planet: Vector2,
		from: Vector2, to: Vector2, ship: Dictionary) -> Array[String]:
	var messages: Array[String] = []
	var records: Dictionary = nav.encounters
	var radius := sensor_range(ship)
	var positions := layout(seed_value,sector,origin,planet)
	for kind in KINDS:
		var id := "%s/%s" % [sector,kind]
		if records.get(id,"seen") != "seen": continue
		var point: Vector2 = positions[kind]
		# The electrical front can be heard on passive radio before the dust enters scanner range.
		var reach := radius + STORM_RADIO_REACH if kind == "storm" else radius
		var closest := from if from.is_equal_approx(to) else Geometry2D.get_closest_point_to_segment(point,from,to)
		var approach := closest.distance_to(point)
		if not records.has(id):
			if approach > reach: continue
			records[id] = "seen"
			messages.append("发现失联货箱，可接近调查。" if kind == "cache" else "预警：带电尘暴在前方。可绕开核心，或消耗 2% 船电启用屏蔽。")
			trace_change("navigation.contact_detected",id,point,{"radius":reach,"from_x":from.x,"from_y":from.y,"kind":kind})
		if kind != "storm" or from.is_equal_approx(to): continue
		if approach <= STORM_CORE:
			var before: float = ship.power
			ship.power = maxf(0.0,before - STORM_POWER)
			records[id] = "crossed"
			messages.append("穿过带电尘暴，电池损失 %.1f%%。" % (before - ship.power))
			trace_change("navigation.contact_resolved",id,point,{"outcome":"crossed","power_before":before,"power_after":ship.power})
		elif from.distance_to(point) <= reach + 0.75 and to.distance_to(point) > reach + 0.75:
			records[id] = "avoided"
			messages.append("已绕开带电尘暴，船电无损。")
			trace_change("navigation.contact_resolved",id,point,{"outcome":"avoided","power_after":ship.power})
	return messages

static func visible(nav: Dictionary, seed_value: int, sector: String, origin: Vector2, planet: Vector2,
		position: Vector2, ship: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var positions := layout(seed_value,sector,origin,planet)
	var radius := sensor_range(ship)
	for kind in KINDS:
		var id := "%s/%s" % [sector,kind]
		var outcome: String = nav.encounters.get(id,"")
		if outcome == "": continue
		var point: Vector2 = positions[kind]
		var distance := position.distance_to(point)
		var cache: bool = kind == "cache"
		var can_act := false
		var detail: String
		match outcome:
			"recovered": detail = "已回收 4 个零件。"
			"avoided": detail = "已从核心外绕过，船电无损。"
			"shielded": detail = "已用 2% 船电完成屏蔽，航道可以通行。"
			"crossed": detail = "已穿越尘暴，冲击已结束。"
			_:
				if cache:
					can_act = distance <= PICKUP_RANGE and ship.parts <= Workshop.CAP - CACHE_PARTS
					detail = "距离货箱 %.1f 格，进入 %.1f 格内可回收 4 零件。" % [distance,PICKUP_RANGE]
					if ship.parts > Workshop.CAP - CACHE_PARTS: detail += " 零件库已满。"
				else:
					can_act = distance <= radius + STORM_RADIO_REACH and ship.power >= SHIELD_POWER
					detail = "电磁预警，核心半径 %.1f 格。穿越损失 8%% 船电，可用 2%% 船电屏蔽或手动绕开。" % STORM_CORE
					if ship.power < SHIELD_POWER: detail += " 船电不足，建议绕行。"
		rows.append({"id":id,"kind":kind,"label":TITLES[kind],"position":point,
			"state":"seen" if outcome == "seen" else "resolved", "outcome":outcome,"detail":detail,
			"action_label":"回收货箱" if cache else "开启屏蔽", "choice":"investigate" if cache else "shield",
			"can_act":can_act,"distance":distance,"risk_radius":0.0 if cache else STORM_CORE})
	return rows

static func resolve(nav: Dictionary, seed_value: int, sector: String, origin: Vector2, planet: Vector2,
		position: Vector2, ship: Dictionary, id: String, choice: String) -> Dictionary:
	for row in visible(nav,seed_value,sector,origin,planet,position,ship):
		if row.id != id: continue
		if row.state != "seen": return {"ok":false,"message":"该信号已处理完毕。"}
		if choice != row.choice or not row.can_act: return {"ok":false,"message":row.detail}
		if choice == "investigate":
			var before: int = ship.parts
			ship.parts += CACHE_PARTS
			nav.encounters[id] = "recovered"
			trace_change("navigation.contact_resolved",id,row.position,{"outcome":"recovered","parts_before":before,"parts_after":ship.parts})
			return {"ok":true,"message":"货箱回收完成，4 个零件已入舰内库存。"}
		var before: float = ship.power
		ship.power -= SHIELD_POWER
		nav.encounters[id] = "shielded"
		trace_change("navigation.contact_resolved",id,row.position,{"outcome":"shielded","power_before":before,"power_after":ship.power})
		return {"ok":true,"message":"已用 2% 船电屏蔽带电尘暴，可沿原航向继续。"}
	return {"ok":false,"message":"当前星区没有探测到这个信号。"}

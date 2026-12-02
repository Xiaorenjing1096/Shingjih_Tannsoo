extends "first_voyage_ui_test.gd"
## One captain, one seed, one fresh ship. Emits an optional mouse replay for the shipped desktop executable.

var driver_file: FileAccess
var next_label := ""
var next_meta := ""
var next_value: Variant
var patient := -1
var delivered := 0
var current := false

func press(prefix: String, meta: String = "", value: Variant = null) -> bool:
	await frames(20)
	var scope: Node = game.overlay if is_instance_valid(game.overlay) else game.page
	for b in scope.find_children("*", "Button", true, false):
		if b.disabled or not b.is_visible_in_tree() or b.is_queued_for_deletion(): continue
		if meta != "":
			if not b.has_meta(meta) or b.get_meta(meta) != value: continue
		elif not b.text.begins_with(prefix): continue
		var a: Node = b.get_parent()
		while a:
			if a is ScrollContainer:
				for tick in 50:
					var bounds: Rect2 = a.get_global_rect()
					var center: Vector2 = b.get_global_rect().get_center()
					if bounds.grow(-3).has_point(center): break
					var down := center.y > bounds.end.y - 3
					var pt := bounds.get_center()
					var wheel := InputEventMouseButton.new()
					wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP
					wheel.position = pt
					wheel.global_position = pt
					wheel.pressed = true
					if driver_file != null:
						driver_file.store_line(JSON.stringify({"x":roundi(pt.x),"y":roundi(pt.y),"wheel":-1 if down else 1,"gate":trace_counts(),"label":"scroll"}))
					root.push_input(wheel, true)
					await frames(3)
				break
			a = a.get_parent()
		next_label = prefix
		next_meta = meta
		next_value = value
		await tap(b.get_global_rect().get_center())
		return true
	return expect(false,"missing active control " + prefix + " " + meta + " " + str(value))

func trace_counts() -> Dictionary:
	var counts := {}
	if not game or game.Activity.file == null: return counts
	for line in FileAccess.get_file_as_string(game.Activity.file.get_path()).split("\n", false):
		var e: Dictionary = JSON.parse_string(line)
		if e.kind == "result" and (e.event.begins_with("route.") or e.event == "ship.medical_wait") or e.kind == "effect" and e.event in ["flight.arrived","surface.unloaded","medical.cleared","medical.admitted","freight.completed"]:
			counts[e.event] = int(counts.get(e.event, 0)) + 1
	return counts

func tap(point: Vector2) -> void:
	if driver_file != null:
		var visible := Rect2(Vector2.ZERO, root.size)
		var row := {"x":roundi(point.x),"y":roundi(point.y),"label":next_label,"meta":next_meta,"value":next_value,"gate":trace_counts(),"visible":visible.has_point(point)}
		var templates := OS.get_environment("STAR_DRIFTER_REPLAY_TEMPLATES")
		if not templates.is_empty():
			await RenderingServer.frame_post_draw
			var area := Rect2i(roundi(point.x)-39, roundi(point.y)-9, 78, 18)
			var tile := root.get_texture().get_image().get_region(area)
			row["template"] = "%02d.png" % (taps + 1)
			tile.save_png(templates.path_join(row.template))
		driver_file.store_line(JSON.stringify(row))
		driver_file.flush()
	next_label = ""
	next_meta = ""
	next_value = null
	await super.tap(point)

func pick_port(target: String) -> void:
	next_label = "map:" + target
	await tap(voyage.chart.get_global_transform_with_canvas() * voyage.chart.plot(target))

func travel(to: String) -> bool:
	if current and voyage.chart.course.size() > 2:
		if not await press("", "sail_course", to): return false
		return await settle(func():return voyage.route.data.port == to and voyage.route.data.dest == "")
	for leg in 5:
		if voyage.route.data.port == to: return true
		if not await press("跃迁至") or not await settle(func():return voyage.route.data.dest == ""): return false
	return expect(false, "course failed: " + to)

func start_run() -> bool:
	var profile := OS.get_environment("STAR_DRIFTER_QA_PROFILE").replace(char(92), "/").trim_suffix("/")
	if profile == "" or not OS.get_user_data_dir().replace(char(92), "/").begins_with(profile + "/"):
		return expect(false, "isolated profile required")
	root.size = Vector2i(1280, 720)
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await frames(5)
	var output := OS.get_environment("STAR_DRIFTER_REPLAY_OUTPUT")
	if not output.is_empty(): driver_file = FileAccess.open(output, FileAccess.WRITE)
	if not await continue_014(): return false
	current = ProjectSettings.get_setting("application/config/version") != "0.12.0"
	return true

func brief(goal: String) -> bool:
	return await press("派遣登陆队") and await press("", "launch_goal", goal)

func play() -> void:
	if not await start_run(): return
	if current:
		if not await press("", "freight_step", "accept_bulk") or not await press("", "freight_step", "course_moon"): return
	else:
		if not await press("材料货舱") or not await press("", "freight_action", "accept_bulk") or not await press("", "freight_action", "course_moon"): return
	if not await travel("moon") or not await brief("standby"): return
	next_label = "site:signal"
	await tap(voyage.chart.get_global_transform_with_canvas() * voyage.chart.label_rect("signal").get_center())
	if not await press("", "field_action", "mission_return") or not await press("", "field_action", "salvage"): return
	if not await settle(func():return voyage.route.data.team.any(func(p):return p.phase == "carrying")):return
	if not await settle(func():return not voyage.route.data.landed):return
	for member in voyage.route.data.last_team:
		if member.status == "escorted": patient = int(member.index)
	if not expect(patient >= 0 and voyage.model.data.crew[patient].has("care"), "rescued worker is in treatment"):return
	if current:
		if not await press("", "freight_step", "gather"): return
	else:
		if not await press("关闭") or not await brief("freight"):return
	if not expect(voyage.route.data.team.size() == 2 and not patient in voyage.model.data.away_team, "two-person mining team leaves casualty on ship"):return
	if not await settle(func():return not voyage.route.data.landed):return
	if voyage.model.data.crew[patient].has("care"):
		if not await press("", "medical_wait", true): return
		if not await settle(func():return not voyage.model.data.crew[patient].has("care")):return
		await frames(24)
	if not expect(not voyage.model.data.crew[patient].has("care"), "casualty cleared for next sortie"):return
	for batch in 3:
		var required := mini(12, 32 - delivered)
		while voyage.model.data.materials.ore < required:
			var had: int = voyage.model.data.materials.ore
			if current:
				if not await press("", "freight_step", "gather"):return
			else:
				if is_instance_valid(game.overlay) and not await press("关闭"):return
				if not await brief("freight"):return
			if not expect(patient in voyage.model.data.away_team, "recovered worker redeployed"):return
			if not await settle(func():return not voyage.route.data.landed):return
			if not expect(voyage.model.data.materials.ore > had, "actual ore unloaded before sealing"):return
		if not await press("", "manifest_action", "load_bulk"):return
		if not current and not await press("", "freight_action", "course_wreck"):return
		var aboard: int = voyage.route.data.freight.aboard
		if not await travel("wreck"):return
		if current:
			if not await press("", "freight_step", "deliver_bulk"):return
		else:
			if not await press("材料货舱") or not await press("", "freight_action", "deliver_bulk"):return
		delivered += aboard
		if delivered == 32:break
		if is_instance_valid(game.overlay) and not await press("关闭"):return
		await pick_port("dock")
		if not await travel("dock") or not await press("靠港整备"):return
		if current:
			if not await press("", "freight_step", "course_moon"):return
		else:
			if not await press("材料货舱") or not await press("", "freight_action", "course_moon"):return
		if not await travel("moon"):return
	if not expect(delivered == 32 and voyage.route.data.operations.get("bulk_completed", false), "completed all batches"): return
	print("PASS endless round | seed 3188 | ", taps, " pointer actions | patient ", patient, " | 3 -> 2 -> 3 | 32 units in three deliveries | jumps ", int(voyage.route.data.jumps))
	quit()

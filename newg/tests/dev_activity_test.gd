extends "res://tests/first_voyage_ui_test.gd"

const Activity = preload("res://scripts/dev_activity.gd")

func play() -> void:
	if not await begin_seeded_sandbox(3188):return
	var private_marker := "qa-private-blueprint-text"
	var source:String = voyage.model.export_blueprint(private_marker)
	voyage.library.paste_form(voyage)
	game.overlay.find_children("*", "TextEdit", true, false)[0].text = source
	if not await press("预览布局"):return
	var disabled_button:Button
	for button in game.overlay.find_children("*", "Button", true, false):
		if button.text == "在船坞应用此布局":disabled_button = button
	if not expect(disabled_button != null and disabled_button.disabled, "layout application is locked away from a dock"):return
	await frames(3)
	await tap(disabled_button.get_global_rect().get_center())
	if not await press("收藏到蓝图库") or not await press("", "saved_plan", true) or not await press("关闭"):return
	var ship_copy = voyage.Voyage.new()
	if not expect(ship_copy.restore(voyage.model.data), "valid ship fixture for blueprint import"):return
	ship_copy.data.yard_access = true
	if not expect(ship_copy.import_blueprint(source), "blueprint application with a custom title succeeds"):return
	if not await press("", "panel_shortcut", "crew") or not await press("", "ship_duty", "engineering"):return
	if not await press("关闭") or not await press("在星图标记勘探卫星"):return
	if not await press("跃迁至"):return
	# A second request while the ship is in flight must leave a rejected command.
	voyage.route_action("land", {"auto_team":true})
	if not await settle(func():return voyage.route.data.dest == ""):return
	voyage.route_action("jump", {"to":"dock"})
	if not await press("菜单") or not await press("保存并返回标题") or not await press("继续沙盒"):return
	if not await settle(func():return game.voyage.route.data.dest == ""):return
	if not OS.is_debug_build():
		if not expect(not DirAccess.dir_exists_absolute(Activity.DIRECTORY), "release build leaves no activity directory"):return
		print("PASS release activity disabled")
		quit()
		return
	var path := Activity.DIRECTORY.path_join(Activity.session + ".jsonl")
	var file := FileAccess.open(path, FileAccess.READ)
	if not expect(file != null, "active trace flushed to disk during play"):return
	var raw := file.get_as_text()
	if not expect(not raw.contains(private_marker), "pasted layout, saved blueprint title and imported title stay out of developer logs"):return
	var rows:Array = []
	for line in raw.split("\n", false):
		var entry = JSON.parse_string(line)
		if not expect(entry is Dictionary and int(entry.seq) == rows.size() + 1 and entry.session == Activity.session, "parseable records in session order"):return
		rows.append(entry)
	var button_ids:Dictionary = {}
	var saves:Dictionary = {}
	var duty := 0
	var jump := 0
	var accepted := false
	var rejected := false
	var arrived := false
	var resumed := false
	var arrival_after_load := false
	var disabled_click := false
	for row in rows:
		match [row.kind, row.event]:
			["action", "ui.button"]:button_ids[int(row.seq)] = true
			["action", "ship.duty"]:
				if row.data.id == "engineering" and button_ids.has(int(row.get("parent", 0))):
					duty = int(row.seq)
			["result", "ship.duty"]:accepted = row.data.ok and int(row.action) == duty
			["action", "route.jump"]:jump = int(row.seq)
			["result", "route.land"]:rejected = not row.data.ok and not str(row.data.message).is_empty()
			["result", "ui.button"]:
				if row.data.get("disabled", false):disabled_click = not row.data.ok
			["effect", "flight.arrived"]:
				if row.data.port == "moon":arrived = jump > 0 and int(row.action) == jump
				if row.data.port == "dock":arrival_after_load = int(row.action) == 0
			["effect", "save.written"]:saves[row.data.sha256] = true
			["effect", "save.read"]:
				if row.data.slot == "sandbox.json" and saves.has(row.data.sha256):resumed = true
	if not expect(duty > 0 and accepted, "physical button and accepted model response share their request chain"):return
	if not expect(disabled_click and rejected and arrived, "disabled click, command rejection and delayed arrival preserve distinct origins"):return
	if not expect(resumed, "loaded voyage matches a previously written snapshot by digest"):return
	if not expect(arrival_after_load, "resumed flight never points at a previous run's command"):return
	if not expect(not game.sim.state.has("dev_activity") and not game.voyage.model.data.has("dev_activity"), "trace is outside player saves"):return
	var padding := "x".repeat(64 * 1024)
	for n in 34:
		Activity.event("qa.segment_fill", {"padding":padding})
		if Activity.part > 1:break
	var second_path := Activity.DIRECTORY.path_join(Activity.session + "-part0002.jsonl")
	if not expect(FileAccess.file_exists(path) and FileAccess.file_exists(second_path), "long session splits without deleting its first segment"):return
	var tail := FileAccess.open(path, FileAccess.READ).get_as_text().strip_edges().rsplit("\n", false, 1)
	var last:Dictionary = JSON.parse_string(tail[-1])
	var next:Dictionary = JSON.parse_string(FileAccess.open(second_path, FileAccess.READ).get_line())
	if not expect(next.seq == last.seq + 1 and int(next.part) == 2, "sequence continues across two segments"):return
	print("PASS developer activity | ", rows.size(), " game records | UI, rejection, reload, redaction, split")
	quit()

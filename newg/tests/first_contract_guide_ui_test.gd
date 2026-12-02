extends "endless_round_ui_test.gd"
## Exercise the first shipment through real controls. Set STAR_DRIFTER_GUIDE_CASE=rescue for the injured return.

func visible_anchor(scope: Node, value: String) -> Control:
	for node in scope.find_children("*", "Control", true, false):
		if node.get_meta("freight_guidance_anchor", "") == value and node.is_visible_in_tree() and not node.is_queued_for_deletion():
			return node
	return null

func checkpoint(id: String, expected_step: String) -> bool:
	var folder := OS.get_environment("STAR_DRIFTER_GUIDE_SHOTS")
	var sizes := [Vector2i(1280,720), Vector2i(896,504)] if folder != "" else [root.size]
	for dims in sizes:
		root.size = dims
		await frames(13)
		# Floating panels settle their size and scrollbars before the coach's next 90 ms refresh.
		for tick in 45:
			if game.coach.freight_step == expected_step: break
			await process_frame
		if folder != "":
			await RenderingServer.frame_post_draw
			var shot := root.get_texture().get_image()
			var file := folder.path_join("%s-%dx%d.png" % [id, dims.x, dims.y])
			if not expect(shot.get_size() == dims and shot.save_png(file) == OK, "captured " + file): return false
		if not expect(game.coach.freight_step == expected_step, "%s at %s: expected %s, got %s" % [id, dims, expected_step, game.coach.freight_step]): return false
		if expected_step != "" and expected_step != "handoff":
			if not expect(game.coach.target.has_area() and game.coach.mouse_filter == Control.MOUSE_FILTER_IGNORE, id + ": guidance highlights a visible control and passes input"): return false
	root.size = Vector2i(1280,720)
	await frames(12)
	return true

func injured_landing() -> bool:
	if not await brief("standby"): return false
	next_label = "site:signal"
	await tap(voyage.chart.get_global_transform_with_canvas() * voyage.chart.label_rect("signal").get_center())
	if not await press("", "field_action", "mission_return") or not await press("", "field_action", "salvage"): return false
	return await settle(func(): return not voyage.route.data.landed)

func play() -> void:
	var injured := OS.get_environment("STAR_DRIFTER_GUIDE_CASE") == "rescue"
	if not await start_run() or not await checkpoint("01-accept", "accept"): return
	if not await press("", "freight_step", "accept_bulk") or not await checkpoint("02-sources", "source"): return
	var sources := visible_anchor(game.page, "sources")
	if not expect(is_instance_valid(sources), "the contract shows its production sites"): return
	for port in ["moon", "planet"]:
		var local_site: String = voyage.route.Freight.source_site(voyage.route, port, voyage.route.data.freight.material)
		var offered := sources.find_children("*", "Button", true, false).any(func(b): return b.get_meta("freight_step", "") == "course_" + port)
		if not expect(offered == (local_site != ""), "offer matches the actual deposit on " + port): return
	if not await press("", "freight_step", "course_moon") or not await checkpoint("03-preview", "sail"): return
	if not await travel("moon") or not await checkpoint("04-landing", "gather"): return
	if injured:
		if not await injured_landing(): return
	else:
		if not await press("", "freight_step", "gather") or not await settle(func(): return not voyage.route.data.landed): return
	var offer := 9 if injured else 6
	var needed := 12 - offer
	var party := 2 if injured else 3
	if not await checkpoint("05-return", "crew" if injured else "batch"): return
	var batch := visible_anchor(game.overlay, "batch") as Label
	var crew := visible_anchor(game.overlay, "crew") as Label
	var choices := visible_anchor(game.overlay, "choices")
	if not expect(batch != null and ("可送 %d" % offer) in batch.text and ("再采 %d" % needed) in batch.text, "manifest states both shipment amounts"): return
	if not expect(is_instance_valid(crew) == injured, "treatment choice matches actual injury"): return
	if injured and not expect("2 人" in crew.text and "留舰" in crew.text, "two can redeploy while a casualty stays aboard"): return
	if not expect(is_instance_valid(choices), "manifest contains actual shipment and collection controls"): return
	var options := PackedStringArray()
	for action in choices.find_children("*", "Button", true, false):
		if not action.disabled and action.is_visible_in_tree(): options.append(action.text)
	if not expect(options.size() == 2 and ("%d人" % party) in "".join(options), "both partial delivery and gathering with the available crew are actionable"): return
	if not await press("", "manifest_action", "load_bulk") or not await travel("wreck"): return
	if not await checkpoint("06-receipt", "deliver") or not await press("", "freight_step", "deliver_bulk"): return
	if not expect(voyage.route.data.freight.delivered == offer, "player may deliver the smaller batch immediately"): return
	if not await checkpoint("07-handoff", "handoff"): return
	await pick_port("dock")
	if not expect(voyage.port_selection == "dock" and voyage.route.freight_coach_stage() == "handoff", "captain freely chooses a service stop while still in port"): return
	if not await travel("dock") or not await checkpoint("08-free-route", ""): return
	if not expect(voyage.route.freight_coach_stage() == "off", "next departure retires the coach"): return
	if not await press("靠港整备") or not await press("", "freight_step", "course_moon") or not await travel("moon"): return
	if not await press("", "freight_step", "gather") or not await settle(func(): return not voyage.route.data.landed): return
	if not expect(visible_anchor(game.overlay, "batch") == null and visible_anchor(game.overlay, "crew") == null, "second return omits introductory advice"): return
	if not await press("", "manifest_action", "load_bulk") or not await travel("wreck") or not await press("", "freight_step", "deliver_bulk"): return
	if not expect(voyage.route.data.freight.delivered > offer and voyage.route.freight_coach_stage() == "off", "normal controls complete a second shipment with the coach retired"): return
	print("PASS first freight guidance | ", ("rescue" if injured else "healthy"), " | ", party, " available | ship ", offer, " or gather ", needed, " | first receipt ", offer, " | delivered after second receipt ", voyage.route.data.freight.delivered)
	quit()

extends "first_voyage_ui_test.gd"
## Collect and deliver the full order through the cargo window and flight controls.

func follow_course(target: String) -> bool:
	for leg in 5:
		if voyage.route.data.port == target:
			return true
		if not await press("跃迁至"): return false
		if not await settle(func(): return voyage.route.data.dest == ""): return false
	return expect(false, "course did not reach " + target)

func play() -> void:
	if not await begin_seeded_sandbox(3188): return
	if not await press("材料货舱") or not await press("", "freight_action", "accept_bulk"): return
	var delivered := 0
	var hops: int = voyage.route.data.jumps
	for batch in 3:
		if not await press("", "freight_action", "course_moon") or not await follow_course("moon"): return
		var required := mini(12, 32 - delivered)
		while voyage.model.data.materials.ore < required:
			if not await press("派遣登陆队") or not await press("", "launch_goal", "freight"): return
			var before: int = voyage.model.data.materials.ore
			if not await settle(func(): return not voyage.route.data.landed): return
			if not expect(voyage.model.data.materials.ore > before, "contract landing returns the requested material"): return
			if voyage.model.data.materials.ore < required and not await press("关闭"): return
		var raw: int = voyage.model.data.materials.ore
		if batch == 1:
			if not await press("查看材料货舱") or not await press("", "freight_action", "load_bulk"): return
		else:
			if not await press("", "manifest_action", "load_bulk"): return
			if not expect(not is_instance_valid(game.overlay) and voyage.yard_destination == "wreck", "sealing from the manifest previews the delivery course directly"): return
		var aboard: int = voyage.route.data.freight.aboard
		if not expect(aboard > 0 and voyage.model.data.materials.ore == raw - aboard, "sealing a batch uses real surveyed stock"): return
		if batch == 1 and not await press("", "freight_action", "course_wreck"): return
		if not await follow_course("wreck"): return
		if batch == 0:
			if not await press("菜单") or not await press("保存并返回标题") or not await press("继续沙盒"): return
			voyage = game.voyage
			if not expect(voyage.route.data.freight.aboard == aboard, "sealed cargo survives save and resume at the destination"): return
		if not await press("材料货舱") or not await press("", "freight_action", "deliver_bulk"): return
		delivered += aboard
		if delivered == 32: break
		if not expect(voyage.route.data.freight.delivered == delivered and voyage.route.data.freight.aboard == 0, "the port credited only the delivered batch"): return
		# Choose a return itinerary via the home refuelling stop.
		if not await press("关闭"): return
		await tap(voyage.chart.get_global_transform_with_canvas() * voyage.chart.plot("dock"))
		if not await follow_course("dock") or not await press("靠港整备") or not await press("材料货舱"): return
	if not expect(delivered == 32 and voyage.route.data.freight.is_empty() and voyage.route.data.operations.get("bulk_completed", false), "full regional order acknowledged"): return
	print("PASS multi-voyage freight | seed 3188 | ", taps, " pointer actions | 3 deliveries totaling ", delivered, " | jumps ", int(voyage.route.data.jumps) - hops)
	quit()

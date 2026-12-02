extends "first_voyage_ui_test.gd"

func play() -> void:
	if not await begin_seeded_sandbox(3188): return
	if not await press("星区航图"): return
	await tap(voyage.chart.get_global_transform_with_canvas() * voyage.chart.plot("relay"))
	if not await press("", "sail_course", "relay"): return
	if not expect(voyage.route.data.flight_plan == ["wreck","relay"], "map commits displayed stops"): return
	if not await press("菜单") or not await press("保存并返回标题") or not await press("继续沙盒"): return
	voyage = game.voyage
	if not expect(voyage.route.data.flight_plan == ["wreck","relay"], "committed map order restored mid-flight"): return
	if not await press("", "stop_course", true): return
	if not await settle(func(): return voyage.route.data.dest == ""): return
	if not expect(voyage.route.data.port == "wreck" and voyage.route.data.jumps == 1, "requested layover costs one leg"): return
	await tap(voyage.chart.get_global_transform_with_canvas() * voyage.chart.plot("moon"))
	if not await press("", "sail_course", "moon"): return
	if not await settle(func(): return voyage.route.data.port == "moon" and voyage.route.data.dest == ""): return
	if not expect(voyage.route.data.jumps == 3 and voyage.route.data.flight_plan.is_empty(), "one command flies both legs and leaves ship at destination"): return
	print("PASS plotted voyage | stop at next port, resume from a save, then fly through to the moon")
	quit()

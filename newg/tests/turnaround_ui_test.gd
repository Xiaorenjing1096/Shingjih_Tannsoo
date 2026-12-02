extends "first_voyage_ui_test.gd"
## Follow the same casualty from a surface incident to two successive launch rosters.

func play() -> void:
	if not await begin_seeded_sandbox(3188): return
	if not await press("星区航图"): return
	await tap(voyage.chart.get_global_transform_with_canvas() * voyage.chart.plot("moon"))
	if not await press("跃迁至"): return
	if not await settle(func(): return voyage.route.data.dest == ""): return
	if not await press("派遣登陆队") or not await press("", "launch_goal", "standby"): return
	if not expect(voyage.route.data.team.size() == 3, "all three crew are initially eligible"): return
	await tap(voyage.chart.get_global_transform_with_canvas() * voyage.chart.label_rect("signal").get_center())
	if not await press("", "field_action", "salvage"): return
	if not await settle(func(): return voyage.route.data.team.any(func(p): return p.phase == "carrying")): return
	await frames(14)
	var carrier: Dictionary = voyage.route.data.team.filter(func(p): return p.phase == "carrying")[0]
	var field_patient := int(carrier.patient)
	var patient_name: String = voyage.model.data.crew[field_patient].name
	var carrier_name: String = voyage.model.data.crew[int(carrier.index)].name
	if not expect(voyage.labels.field_status[int(carrier.patient)].text.contains(carrier_name) and voyage.labels.field_status[int(carrier.patient)].text.contains("返艇"), "casualty card identifies the rescuer and destination"): return
	if not expect(voyage.labels.field_status[int(carrier.index)].text.contains(patient_name), "escort card identifies the patient"): return
	if not await settle(func(): return voyage.labels.crew_recall.is_visible_in_tree()): return
	if not expect(voyage.labels.crew_readiness.text.contains("已上艇") and not voyage.model.data.crew[field_patient].has("care"), "standby landing explains shipboard treatment starts after the team's return"): return
	if not await press("", "crew_recall", true): return
	if not await settle(func(): return not voyage.route.data.landed): return
	var escorted: Array = voyage.route.data.last_team.filter(func(p): return p.status == "escorted")
	if not expect(escorted.size() == 1 and escorted[0].rescuer >= 0, "a teammate physically escorted the casualty"): return
	var patient := int(escorted[0].index)
	if not expect(voyage.model.data.crew[patient].has("care"), "treatment began when the rescued team disembarked"): return
	var case_id: String = str(voyage.model.data.crew[patient].care.case_id)
	if not await press("关闭") or not await press("菜单") or not await press("保存并返回标题"): return
	if not await press("继续沙盒"): return
	voyage = game.voyage
	if not expect(str(voyage.model.data.crew[patient].care.case_id) == case_id, "same patient and course of treatment after reload"): return
	if not expect(voyage.labels.crew_readiness.is_visible_in_tree() and voyage.labels.crew_readiness.text.contains(patient_name) and voyage.labels.crew_readiness.text.contains("可出勤 2/3"), "orbit shows live availability and the patient's treatment after reload"): return
	if not await press("派遣登陆队") or not await press("", "launch_goal", "standby"): return
	if not expect(voyage.route.data.team.size() == 2 and not patient in voyage.model.data.away_team, "captain launches a reduced team while treatment continues"): return
	if not expect(voyage.labels.crew_readiness.text.contains("2 人出勤中") and voyage.labels.crew_readiness.text.contains(patient_name), "surface view keeps the recovering third member visible"): return
	if not await press("", "field_action", "return_ship"): return
	if not await settle(func(): return not voyage.route.data.landed): return
	if not await press("关闭") or not await press("", "wait_for_crew", true): return
	if not await settle(func(): return not voyage.model.data.crew[patient].has("care")): return
	await frames(36)
	if not expect(voyage.labels.crew_readiness.text == "可出勤 3/3", "cleared crew counted in the orbit view"): return
	if not await press("派遣登陆队") or not await press("", "launch_goal", "standby"): return
	if not expect(voyage.route.data.team.size() == 3 and patient in voyage.model.data.away_team, "the recovered crew member actually deploys again"): return
	if not check_case_trace(patient, case_id): return
	print("PASS rescue and redeployment | seed 3188 | ", taps, " pointer actions | crew 3 -> 2 -> 3 | case ", case_id)
	quit()

func check_case_trace(patient: int, case_id: String) -> bool:
	if not OS.is_debug_build(): return true
	var events: Array = []
	var expected := ["surface.injured", "surface.rescue_assigned", "surface.first_aid", "surface.escort_started",
		"surface.patient_aboard", "medical.admitted", "medical.cleared"]
	var trace: FileAccess = game.Activity.file
	if not expect(trace != null, "development session has a durable activity trace"): return false
	for line in FileAccess.get_file_as_string(trace.get_path()).split("\n", false):
		var row: Dictionary = JSON.parse_string(line)
		if row.event in expected and int(row.data.get("crew", -1)) == patient:
			if row.event.begins_with("medical.") and str(row.data.case_id) != case_id: continue
			events.append(row.event)
	return expect(events == expected, "each stage of this casualty was logged exactly once in order: " + str(events))

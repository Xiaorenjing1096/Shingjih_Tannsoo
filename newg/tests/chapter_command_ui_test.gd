extends "res://tests/first_voyage_ui_test.gd"
## Use only the player-facing ship objectives through the opening engineering task.

func play() -> void:
	var isolated:=OS.get_environment("STAR_DRIFTER_QA_PROFILE").replace(char(92),"/").trim_suffix("/")
	if isolated=="" or not OS.get_user_data_dir().replace(char(92),"/").begins_with(isolated+"/"):
		printerr("Use the isolated first-voyage runner.");quit(2);return
	root.size=Vector2i(1280,720)
	game=load("res://main.tscn").instantiate();root.add_child(game);await frames(5)
	game.sound.enabled=false;game.sound.music=false
	if not await press("教学章节") or not await press("第一章"):return
	if not expect(game.mode=="story" and game.opening_story!=null,"chapter new game opens story primer"):return
	for page in 3:
		game.opening_story.next_page()
		await frames(2)
	if not await press("舰务任务") or not await press("","ship_duty","engineering"):return
	if not expect(game.sim.state.duty=="engineering" and not game.blocking_dialog(),"nonmodal chapter duty controls"):return
	if not await press("关闭"):return
	await tap(game.board.tutorial_rect("power").get_center())
	if not expect(game.room=="power","cabin selects directly"):return
	await tap(game.palette_buttons.reactor.get_global_rect().get_center())
	await frames(28)
	var target:Rect2=game.board.tutorial_rect("power",Vector2i(0,1))
	await tap(target.get_center())
	if not await settle(func():return game.sim.state.cabins.power.items.any(func(it):return it.id=="reactor" and not it.installing)):return
	if not await settle(func():return game.actions_box.get_children().any(func(b):return b is Button and b.get_meta("job_id","")=="start" and not b.disabled)):return
	if not await press("","job_id","start"):return
	if not await settle(func():return game.sim.state.flags.get("start",false)):return
	print("PASS chapter room -> planned reactor -> automatic builder -> two-person startup without selecting any crew")
	quit()

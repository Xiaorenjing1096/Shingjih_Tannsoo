extends "res://tests/ship_terminal_ui_test.gd"
## A new endless run starts with empty space, three stocked beds, and no rooms.

const Medical=preload("res://scripts/ship_medical.gd")
const Freight=preload("res://scripts/freight_contracts.gd")

func tap_cell(cell: Vector2i) -> void:
	await tap(voyage.board.get_global_transform_with_canvas()*voyage.board._screen((Vector2(cell)+Vector2(0.5,0.5))*voyage.board.CELL))

func drag_cells(start: Vector2i,finish: Vector2i) -> void:
	var from:Vector2=voyage.board.get_global_transform_with_canvas()*voyage.board._screen((Vector2(start)+Vector2(0.5,0.5))*voyage.board.CELL)
	var to:Vector2=voyage.board.get_global_transform_with_canvas()*voyage.board._screen((Vector2(finish)+Vector2(0.5,0.5))*voyage.board.CELL)
	await move(from)
	var mouse:=InputEventMouseButton.new()
	mouse.button_index=MOUSE_BUTTON_LEFT;mouse.position=from;mouse.global_position=from;mouse.pressed=true
	root.push_input(mouse,true)
	await frames(2)
	var previous:Vector2=from
	for index in range(1,9):
		var point:Vector2=from.lerp(to,index/8.0)
		var motion:=InputEventMouseMotion.new()
		motion.position=point;motion.global_position=point;motion.relative=point-previous;motion.button_mask=MOUSE_BUTTON_MASK_LEFT
		root.push_input(motion,true)
		previous=point
		await frames(1)
	mouse.position=to;mouse.global_position=to;mouse.pressed=false
	root.push_input(mouse,true)
	await frames(4)

func play() -> void:
	var profile:=OS.get_environment("STAR_DRIFTER_QA_PROFILE").replace("\\","/").trim_suffix("/")
	if not expect(profile!="" and OS.get_user_data_dir().replace("\\","/").begins_with(profile+"/") and not FileAccess.file_exists("user://sandbox.json"),"isolated blank profile"):return
	shots=OS.get_environment("STAR_DRIFTER_HUD_SHOTS")
	root.size=Vector2i(896,504) if OS.get_environment("STAR_DRIFTER_HUD_SMALL")=="1" else Vector2i(1280,720)
	game=load("res://main.tscn").instantiate()
	root.add_child(game)
	await frames(8)
	game.sound.enabled=false
	game.sound.music=false
	if not await click("",null,"无尽探索"):return
	var seed_input:LineEdit=game.overlay.find_children("*","LineEdit",true,false)[0]
	seed_input.text="9027"
	if not await click("",null,"启航探索"):return
	if not await finish_opening():return
	voyage=game.voyage
	await frames(6)
	if not expect(voyage.model.data.cells.is_empty() and voyage.model.data.modules.is_empty() and voyage.model.data.rooms.is_empty(),"no prebuilt deck, walls or rooms"):return
	if not expect(voyage.model.module_stock_count("bed")==3 and int(voyage.model.data.parts)==120,"three stocked beds and assembly grant"):return
	for id in voyage.model.blueprints:
		if not expect(voyage.model.module_stock_count(id)>=1,"starter stock contains "+id):return
	var reactor_bill:Dictionary=voyage.model.build_cost("install","reactor",1,"combined")
	if not expect(int(reactor_bill.get("parts",0))==2 and int(reactor_bill.get("ore",0))==2 and int(reactor_bill.get("silica",0))==2,"normal device construction requires parts and raw materials together: "+str(reactor_bill)):return
	await capture("blank-empty")
	if not await click("terminal_feature","refit"):return
	voyage.select_tool("hull")
	await frames(2)
	await drag_cells(Vector2i(0,0),Vector2i(7,0))
	if not expect(voyage.model.data.cells.size()>=8,"one mouse drag creates a deck row: %d cells, %s"%[voyage.model.data.cells.size(),voyage.model.data.message]):return
	for y in range(1,5):
		if not expect(voyage.model.command("hull",{"x":0,"y":y,"w":8,"h":1}),"adjacent deck row %d"%y):return
	if not expect(voyage.model.data.cells.size()==40 and voyage.model.data.setup.deck_built,"mouse drag builds rows on blank space: %d cells, %s"%[voyage.model.data.cells.size(),voyage.model.data.message]):return
	voyage.select_tool("wall")
	await frames(2)
	if not expect(voyage.tool=="wall","wall line tool selected"):return
	await drag_cells(Vector2i(0,0),Vector2i(0,4))
	var walls:Array=[]
	for key in voyage.model.data.cells:
		if voyage.model.data.cells[key]=="wall":walls.append(key)
	if not expect(walls.size()>=4,"mouse drag builds a wall row: %d walls, %s"%[walls.size(),voyage.model.data.message]):return
	for key in walls:
		var xy:PackedStringArray=key.split(",")
		if not expect(voyage.model.command("erase",{"x":int(xy[0]),"y":int(xy[1])}),"temporary wall erased"):return
	await capture("blank-deck")
	if not await click("build_group","devices"):return
	var bed_card:Button=control("terminal_build","bed")
	if not expect(bed_card!=null and bed_card.tooltip_text.contains("工人建造 Lv1"),"device unlock text names the worker construction level"):return
	for spot in [Vector2i(1,0),Vector2i(3,0),Vector2i(5,0)]:
		if not await click("terminal_build","bed"):return
		await tap_cell(spot)
	if not expect(voyage.model.data.modules.filter(func(m):return m.id=="bed" and not m.has("site")).size()==3 and voyage.model.module_stock_count("bed")==0,"three initial beds deploy from stock: %d beds, stock %d, %s"%[voyage.model.data.modules.filter(func(m):return m.id=="bed").size(),voyage.model.module_stock_count("bed"),voyage.model.data.message]):return
	if not await click("terminal_build","reactor"):return
	await tap_cell(Vector2i(1,2))
	if not expect(voyage.model.data.modules.any(func(m):return m.id=="reactor" and not m.has("site")) and voyage.model.data.production>=6.0,"standalone reactor works beside a bed without a recipe room: "+str(voyage.model.data.message)):return
	var reactor:Dictionary=voyage.model.data.modules.filter(func(m):return m.id=="reactor")[0]
	var operation:Array[Vector2i]=voyage.model.operation_cells(reactor)
	if not expect(operation.size()==2 and operation.all(func(c):return voyage.model.data.cells.get("%d,%d"%[c.x,c.y],"")=="floor"),"controlled device reserves two deck cells"):return
	var turned:=reactor.duplicate(true);turned.rot=1
	if not expect(voyage.model.operation_cells(turned)!=operation,"device orientation moves its operation zone"):return
	if not expect(not voyage.model.command("wall",{"x":operation[0].x,"y":operation[0].y}),"walls cannot enter an operation zone"):return
	if not expect(not voyage.model.command("install",{"module":"cabinet","x":operation[0].x,"y":operation[0].y,"rot":0}),"other devices cannot enter an operation zone"):return
	if not expect(voyage.model.command("install",{"module":"medbed","x":6,"y":2,"rot":0}),"medical bed installs without walls: "+str(voyage.model.data.message)):return
	if not expect(voyage.model.command("install",{"module":"rack","x":7,"y":2,"rot":0}),"single rack installs without walls: "+str(voyage.model.data.message)):return
	voyage.terminal.refresh(true)
	Medical.admit(voyage.model.data,0)
	Medical.assign(voyage.model)
	var medical_bed:Dictionary=voyage.model.data.modules.filter(func(m):return m.id=="medbed")[0]
	voyage.model.data.crew[0].x=float(int(medical_bed.x)-1)
	voyage.model.data.crew[0].y=float(medical_bed.y)
	voyage.model.data.crew[0].path=[]
	voyage.model.data.crew[0].target={"uid":int(medical_bed.uid)}
	if not expect(Medical.conditions(voyage.model,0).ward,"powered medical bed works inside a mixed device area"):return
	if not expect(Freight.capacity(voyage.model.data)==8,"one rack independently adds one cargo batch"):return
	if not expect(voyage.model.time_ready_reason()=="","guided construction satisfies first-sail preparation"):return
	voyage.terminal.open("refit")
	await frames(4)
	voyage.terminal.scroll.set_deferred("scroll_vertical",0)
	await frames(3)
	await capture("blank-ready")
	if not await click("preflight_start"):return
	if not expect(voyage.model.data.time_started and not voyage.model.data.paused,"first sail clock begins after construction guidance"):return
	print("PASS blank ship | ",root.size," | ",clicks," pointer actions | ",checks," checks | beds ",voyage.model.data.modules.filter(func(m):return m.id=="bed").size()," | deck ",voyage.model.data.cells.size())
	quit()

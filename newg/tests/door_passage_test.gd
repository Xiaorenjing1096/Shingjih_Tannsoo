extends SceneTree

const Sim=preload("res://scripts/sim.gd")
const StoryBoard=preload("res://scripts/ship_board.gd")
const Voyage=preload("res://scripts/voyage_sim.gd")
const Deck=preload("res://scripts/voyage_board.gd")
const Passage=preload("res://scripts/door_passage.gd")
var checks:=0
var failures:=0

func _initialize() -> void:call_deferred("run")

func expect(ok:bool,message:String) -> void:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL ",message)

func chapter(room:String) -> void:
	var sim=Sim.new()
	var board=StoryBoard.new()
	root.add_child(board);board.set_view(sim);board.size=Vector2(850,415)
	var i:int=sim.ROOM_IDS.find(room)
	var gate:=sim._global_cell(room,2,0)
	var c:Dictionary=sim.state.crew[0]
	c.wx=gate.x;c.wy=3
	sim.state.crew[1].wx=0;sim.state.crew[2].wx=26
	for p in sim.state.crew:sim._position(p)
	board._update_crew(0)
	expect(sim.command("move",{"index":0,"room":room,"x":3,"y":1}),"assign movement into "+room)
	var center:float=board._grid_rect(i).position.x+(sim.rooms[i].door_x+0.5)*board.CELL
	var drift:=0.0
	var max_frame:=0.0
	var seen:=0
	var previous:Vector2=board._crew_pos[0]
	for tick in 180:
		sim.step(1.0/60)
		board._update_crew(1.0/60)
		var feet:Vector2=board._crew_pos[0]
		if feet.y>119 and feet.y<151:
			seen+=1
			drift=maxf(drift,absf(feet.x-center))
		max_frame=maxf(max_frame,previous.distance_to(feet))
		previous=feet
		if c.job=="":break
	expect(seen>=12 and drift<0.01,"foot stays on painted door center in "+room)
	expect(max_frame<2.5,"no discontinuity between compartment and hall in "+room)
	expect(c.job=="" and c.room==room and c.x==3 and c.y==1,"walk turns inside and finishes in "+room)
	board.free()

func sailing() -> void:
	var ship=Voyage.new()
	ship.from_prologue(Sim.new())
	var c:Dictionary=ship.data.crew[0]
	c.x=6.0;c.y=4.0
	var door:=Vector2i(8,5)
	expect(ship.door_axis(door)==Vector2i.DOWN,"original engine door opens vertically")
	expect(ship.command("move",{"index":0,"x":11,"y":4}),"start along corridor")
	ship.step(0.15)
	expect(ship.command("move",{"index":0,"x":8,"y":7}),"change destination between cell centers")
	var board=Deck.new()
	root.add_child(board);board.set_view(ship)
	var drift:=0.0
	var watched:=0
	for n in 260:
		ship.step(1.0/60)
		if c.y>4.5 and c.y<5.5:
			watched+=1
			var feet:Vector2=board._crew_feet()[0]
			drift=maxf(drift,absf(feet.x-(door.x+0.5)*board.CELL))
		if c.job=="":break
	expect(watched>15 and drift<0.01,"rendered footsteps align with the engine door after retargeting")
	expect(c.x==8 and c.y==7 and c.job=="","crew finishes movement in room")
	var cells:={"0,0":"door","0,-1":"wall","0,1":"wall","-1,0":"floor","1,0":"floor"}
	var axes:=Passage.axes(cells,{"0,0":true})
	expect(axes["0,0"]==Vector2i.RIGHT,"custom door in vertical wall opens horizontally")
	expect(Passage.allowed(axes,"-1,0","0,0",Vector2i.RIGHT) and not Passage.allowed(axes,"0,0","0,1",Vector2i.DOWN),"no side entry or turn through frame")
	var path:Array=[[8,5],[8,6]]
	ship.Traffic.align_departure(path,Vector2(7.7,4))
	expect(path.front()==[8,4],"mid-edge replan visits the junction before turning")
	board.free()

func run() -> void:
	chapter("power");chapter("cargo");sailing()
	print("Door passage: %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)

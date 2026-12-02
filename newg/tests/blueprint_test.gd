extends SceneTree
## Headless model regression. Never opens a user's save slot.

const Voyage = preload("res://scripts/voyage_sim.gd")
const Prologue = preload("res://scripts/sim.gd")
const SAMPLE := "res://data/blueprints/courier.json"
var ship = Voyage.new()
var checks := 0
var failures := 0

func check(ok:bool,label:String) -> bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL ",label," | ",ship.data.get("message",""))
	return ok

func _initialize() -> void:
	var old=Prologue.new()
	for item in old.state.cabins.life.items:item.broken=false
	for spec in [["power","reactor",0,1],["life","oxygen",4,0],["galley","kitchen",3,1],["bridge","nav",3,0],["med","cabinet",3,1]]:
		old.state.cabins[spec[0]].items.append({"id":spec[1],"x":spec[2],"y":spec[3],"broken":false})
	old.state.parts=12
	check(ship.from_prologue(old),"create chartered ship")
	fittings()
	trim_hull()
	check_sample()
	unfinished_wing()
	invalid_input()
	print("Blueprint and shipyard regression: ",checks," checks, ",failures," failures")
	quit(1 if failures>0 else 0)

func fittings() -> void:
	var starting_parts:int=ship.data.parts
	check(ship.data.decorations.size()==10 and ship.decor_at(0,4,"w").id=="prow","ten individually editable exterior fittings")
	var fitting:={"x":0,"y":0,"edge":"n","id":"window","color":"coral","rot":1}
	check(ship.command("decorate",fitting),"install port on north hull")
	check(ship.data.parts==starting_parts-1 and ship.decor_at(0,0,"n")==fitting,"bill fitting installation")
	fitting.color="violet"
	fitting.rot=2
	check(ship.command("decorate",fitting) and ship.data.parts==starting_parts-1 and ship.decor_at(0,0,"n")==fitting,"rotate and repaint existing mount")
	var reloaded=Voyage.new()
	check(reloaded.restore(JSON.parse_string(JSON.stringify(ship.data))) and reloaded.decor_at(0,0,"n")==fitting,"restore painted exterior and history")
	check(ship.command("remove_decor",fitting) and ship.decor_at(0,0,"n").is_empty() and ship.data.parts==starting_parts,"remove and recover part")
	check(ship.command("undo") and ship.decor_at(0,0,"n")==fitting,"undo removal")
	check(ship.command("undo") and ship.decor_at(0,0,"n").color=="coral","undo repaint")
	check(ship.command("undo") and ship.decor_at(0,0,"n").is_empty() and ship.data.parts==starting_parts,"undo fitting installation")
	check(ship.command("hull",{"x":24,"y":4}) and ship.decor_at(23,4,"e").is_empty(),"expansion removes covered beacon")
	check(ship.command("undo") and ship.decor_at(23,4,"e").id=="beacon","undo expansion restores beacon")
	var legacy:Dictionary=ship.data.duplicate(true)
	legacy.erase("decorations")
	legacy.erase("yard_access")
	check(reloaded.restore(legacy) and reloaded.data.decorations.size()==10 and reloaded.data.yard_access,"migrate old save with original silhouette and port access")
	legacy.decorations=[]
	check(reloaded.restore(legacy) and reloaded.data.decorations.is_empty(),"saved bare hull stays bare")
	ship.data.yard_access=false
	for action in ["hull","trim","wall","door","erase","install","move_module","rotate","remove","undo","decorate","remove_decor"]:
		check(ship.preview(action,fitting).contains("船坞") and not ship.command(action,fitting),"deny construction in flight: "+action)
	check(ship.command("select",{"index":1}),"crew orders remain available")
	check(ship.command("toggle_door",{"x":2,"y":3}) and ship.command("toggle_door",{"x":2,"y":3}),"operate hatch in transit")
	check(not ship.import_blueprint(ship.export_blueprint()),"no refits away from yard")
	ship.data.yard_access=true

func geometry() -> Dictionary:
	return {"layout":ship.export_blueprint(),"parts":ship.data.parts,"food":ship.data.food,"fuel":ship.data.fuel,
		"crew":ship.data.crew.duplicate(true),"history":ship.data.history.duplicate(true),"next_uid":ship.data.next_uid}

func trim_hull() -> void:
	var stock:Dictionary=ship.data.duplicate(true)
	for pos in [{"x":500,"y":0},{"x":5,"y":3},{"x":0,"y":0}]:
		check(not ship.command("trim",pos),"reject empty space, interior or occupied module: "+str(pos))
	var outer:={"x":24,"y":4}
	check(ship.command("hull",{"cells":[[24,4],[25,4]]}),"construct narrow extension")
	var before:=geometry()
	check(ship.preview("trim",outer).contains("断开") and not ship.command("trim",outer) and before==geometry(),"do not separate ship segments even when outer segment is empty")
	check(ship.command("trim",{"x":25,"y":4}) and not ship.data.cells.has("25,4"),"trim free end")
	check(ship.command("door",outer) and ship.command("toggle_door",outer),"install and close edge hatch")
	for edge in ["e","s"]:
		check(ship.command("decorate",{"x":24,"y":4,"edge":edge,"id":"beacon","color":"amber","rot":1}),"mount two fittings on cut site "+edge)
	var parts:int=ship.data.parts
	check(ship.command("trim",outer) and ship.data.parts==parts+1 and not ship.data.doors.has("24,4"),"trim returns one hull part and removes hatch")
	check(ship.decor_at(24,4,"e").is_empty() and ship.decor_at(24,4,"s").is_empty(),"trim uninstalls every fitting on cell")
	check(ship.command("undo") and ship.data.cells["24,4"]=="door" and ship.data.doors["24,4"]==false and ship.data.parts==parts,"undo restores hatch including closed state and correct budget")
	check(ship.decor_at(24,4,"e").id=="beacon" and ship.decor_at(24,4,"s").rot==1,"undo restores all trimmed exterior fittings")
	var plan:Dictionary=JSON.parse_string(ship.export_blueprint())
	plan.modules=[{"x":0,"y":0,"id":"rack","rot":0},{"x":6,"y":0,"id":"rack","rot":0}]
	plan.decorations=[]
	plan.cells=[]
	for x in 7:
		plan.cells.append([x,0,"floor"])
		plan.cells.append([x,1,"wall"])
	check(ship.import_blueprint(JSON.stringify(plan)),"test hull has a structural spine and a single crew passage")
	for i in 3:
		ship.data.crew[i].x=[1,2,4][i]
		ship.data.crew[i].y=0
	check(ship.preview("trim",{"x":1,"y":0}).contains("船员") and not ship.command("trim",{"x":1,"y":0}),"deny cutting underneath crew")
	before=geometry()
	check(not ship.command("trim",{"x":3,"y":0}) and before==geometry(),"preserve crew passage even when structural spine remains connected")
	check(ship.restore(stock),"restore original ship after trim regression")

func check_sample() -> void:
	var stock:=str(ship.export_blueprint("出厂布局"))
	var decoded:Dictionary=JSON.parse_string(stock)
	check(decoded.size()==6 and decoded.has_all(["format","version","name","cells","modules","decorations"]) and decoded.modules[0].size()==4,"portable format excludes campaign state")
	var before:Dictionary=ship.data.duplicate(true)
	var own:Dictionary=ship.preview_blueprint(stock)
	check(own.ok and int(own.get("cost",-1))==0 and not own.has("plan"),"preview original chartered ship for zero: "+str(own))
	check(before==ship.data,"preview has no side effects")
	ship.data.materials={"ore":100,"ice":100,"silica":100,"fiber":100}
	before=ship.data.duplicate(true)
	var sample:=FileAccess.get_file_as_string(SAMPLE)
	var review:Dictionary=ship.preview_blueprint(sample)
	if not check(review.ok,"shipped sample parses on the starter layout: "+str(review)):return
	check(review.cost==10 and review.affordable and review.cells==222 and review.modules==16 and review.decorations==12,"sample preview and affordable delta: "+str(review))
	var starting_parts:int=ship.data.parts
	var original:Dictionary=ship.item_at(6,0)
	var battery:Dictionary={}
	for item in ship.data.modules:
		if item.id=="battery":battery=item
	if not check(not battery.is_empty(),"baseline battery"):return
	battery.broken=true
	var battery_uid:int=battery.uid
	var crew:Dictionary=ship.data.crew[1].duplicate(true)
	ship.data.parts=review.cost-1
	var transfer_before:=geometry()
	check(not ship.import_blueprint(sample) and transfer_before==geometry(),"insufficient funds leaves ship untouched")
	ship.data.parts=starting_parts
	if not check(ship.import_blueprint(sample),"apply sample"):return
	var installed:Dictionary=ship.item_at(11,7)
	check(installed.get("uid")==battery_uid and installed.get("rot")==1 and installed.get("broken")==true,"reuses even damaged relocated battery without repairing")
	if not original.is_empty():check(ship.item_at(6,0).uid==original.uid,"preserve stationary module UID")
	check(ship.data.parts==starting_parts-10 and ship.data.food==before.food and ship.data.fuel==before.fuel and ship.data.power==before.power,"charge only quote and preserve stores")
	for field in ["name","role","hp","hunger","energy"]:
		check(ship.data.crew[1][field]==crew[field],"retain crew "+field)
	check(ship.data.history.is_empty() and ship.decor_at(25,4,"e").id=="beacon","new layout replaces old build history and moves beacon")
	check(ship.data.cells.has("25,4") and ship.item_at(25,3).id=="rack","new cargo bay is playable")
	ship.step(55.0)
	# Ship duties may spend parts repairing the damaged battery during construction.
	var before_reimport:int=ship.data.parts
	check(ship.preview_blueprint(sample).cost==0 and ship.import_blueprint(sample) and ship.data.parts==before_reimport,"reimport is free and provides no rewards")
	var before_downsize:int=ship.data.parts
	check(ship.import_blueprint(stock) and ship.data.parts==before_downsize,"smaller blueprint never creates resources")

func unfinished_wing() -> void:
	# This corner sits against a solid bulkhead, with no interior hatch yet.
	check(ship.command("hull",{"x":-1,"y":3}),"player can lay an unfinished wing")
	var layout:String=ship.export_blueprint("未开门的侧舱")
	var own:Dictionary=ship.preview_blueprint(layout)
	check(own.ok and own.cost==0 and ship.import_blueprint(layout),"local ship with a sealed empty compartment can be shared and reloaded")
	var replacement:Dictionary=JSON.parse_string(layout)
	replacement.decorations=[]
	replacement.modules=[]
	replacement.cells=[[50,0,"floor"],[51,0,"door",false],[52,0,"floor"],[53,0,"floor"]]
	check(ship.import_blueprint(JSON.stringify(replacement)),"closed accessible hatches are valid on a replacement hull")
	var places:Dictionary={}
	for c in ship.data.crew:
		var k:String=ship._key(int(c.x),int(c.y))
		places[k]=true
		check(ship.data.cells.get(k)=="floor","relocated crew have a safe standing place")
	check(places.size()==3 and not ship.data.doors["51,0"],"three distinct positions and hatch state preserved")
	ship.data.parts=50
	check(ship.import_blueprint(layout)==false,"restoring a large original ship still requires construction materials")
	ship.data.parts=1000
	ship.command("select",{"index":0})
	check(ship.import_blueprint(layout),"resume real ship for validation cases")

func invalid_input() -> void:
	var good:Dictionary=JSON.parse_string(ship.export_blueprint())
	var variants:Array=["{}","["," ".repeat(256*1024+1)]
	var bad:Dictionary=good.duplicate(true)
	bad["parts"]=99999
	variants.append(JSON.stringify(bad))
	for field in ["format","version","name","cells","modules","decorations"]:
		bad=good.duplicate(true)
		bad.erase(field)
		variants.append(JSON.stringify(bad))
		for malformed in [null,{},[],false]:
			if malformed is Array and field in ["modules","decorations"]:continue
			bad=good.duplicate(true)
			bad[field]=malformed
			variants.append(JSON.stringify(bad))
	for cell in [[0,0,"floor"],[9999,1,"wall"],[null,0,"floor"],[24,4,"door",1],[24,4,"door"],[24,4,"floor",true],[25,10,"floor"]]:
		bad=good.duplicate(true)
		bad.cells.append(cell)
		variants.append(JSON.stringify(bad))
	for override in [{"x":-30},{"y":0.5},{"rot":4},{"id":"other"},{"uid":15}]:
		bad=good.duplicate(true)
		bad.modules[0].merge(override,true)
		variants.append(JSON.stringify(bad))
	for field in ["x","y","id","rot"]:
		bad=good.duplicate(true)
		bad.modules[0][field]={}
		variants.append(JSON.stringify(bad))
	bad=good.duplicate(true)
	bad.modules.append(bad.modules[0])
	variants.append(JSON.stringify(bad))
	for override in [{"edge":"e"},{"edge":"left"},{"rot":-1},{"color":"unknown"},{"id":"other"}]:
		bad=good.duplicate(true)
		bad.decorations[0].merge(override,true)
		variants.append(JSON.stringify(bad))
	bad=good.duplicate(true)
	bad.decorations.append(bad.decorations[0])
	variants.append(JSON.stringify(bad))
	bad=good.duplicate(true)
	bad.modules=[]
	bad.decorations=[]
	bad.cells=[[0,0,"floor"],[1,0,"wall"],[2,0,"floor"],[3,0,"floor"]]
	variants.append(JSON.stringify(bad))
	bad.cells=[[0,0,"floor"],[1,0,"floor"]]
	variants.append(JSON.stringify(bad))
	bad.cells=[[0,0,"floor"],[1,0,"floor"],[2,0,"floor"],[3,0,"floor"],[4,0,"wall"],[5,0,"floor"],[6,0,"floor"],[7,0,"floor"],[8,0,"floor"]]
	bad.modules=[{"x":0,"y":0,"id":"rack","rot":0},{"x":8,"y":0,"id":"rack","rot":0}]
	variants.append(JSON.stringify(bad))
	var before:=geometry()
	for i in variants.size():
		var review:Dictionary=ship.preview_blueprint(variants[i])
		check(not review.ok and not ship.import_blueprint(variants[i]) and geometry()==before,"reject malformed or unreachable layout atomically #"+str(i))

extends SceneTree
## Raw construction, processing and inventory persistence without using a save slot.
const Voyage = preload("res://scripts/voyage_sim.gd")
const Prologue = preload("res://scripts/sim.gd")
const Workshop = preload("res://scripts/dock_workshop.gd")
var ship = Voyage.new()
var total:=0
var failures:=0

func verify(ok:bool,label:String) -> void:
	total+=1
	if ok:return
	failures+=1
	printerr("FAIL ",label," | ",ship.data.get("message",""))

func _initialize() -> void:
	ship.from_prologue(Prologue.new())
	migration()
	raw_building()
	processing()
	sharing()
	print("Workshop economy: ",total," checks, ",failures," failures")
	quit(0 if failures==0 else 1)

func save_copy() -> Dictionary:
	return JSON.parse_string(JSON.stringify(ship.data))

func migration() -> void:
	verify(ship.data.materials==Workshop.empty_materials() and ship.data.build_payment=="parts","initial voyage uses parts and starts with an empty cargo hold")
	var old:=save_copy()
	old.erase("materials")
	old.erase("build_payment")
	verify(ship.restore(old) and ship.data.materials==Workshop.empty_materials(),"v0.5 save migrates to empty inventory")
	for bad in [null,{},[],{"ore":-1,"ice":0,"silica":0,"fiber":0},{"ore":0.5,"ice":0,"silica":0,"fiber":0},{"ore":Workshop.CAP+1,"ice":0,"silica":0,"fiber":0},{"ore":0,"ice":0,"silica":0,"fiber":0,"parts":25}]:
		var record:=old.duplicate(true)
		record.materials=bad
		verify(not ship.restore(record),"invalid saved inventory is rejected")
	old.build_payment="free"
	verify(not ship.restore(old),"invalid stored payment method rejected")
	verify(Workshop.can_receive(ship.data.materials,{"ore":3,"fiber":0}) and not Workshop.can_receive(ship.data.materials,{"ore":-1}) and not Workshop.can_receive(ship.data.materials,{"wood":3}),"cargo transfer validates all keys and values")
	verify(not Workshop.can_receive({"ore":Workshop.CAP,"ice":0,"silica":0,"fiber":0},{"ore":1}),"cargo transfer checks full hold")

func raw_building() -> void:
	var args:={"cells":[[23,4],[24,4],[25,4],[25,4]]}
	verify(ship.set_build_payment("materials"),"switch to raw materials")
	verify(ship.build_cost("hull","",2)=={"ore":2} and ship.build_cost("install","nav")=={"ore":1,"silica":3},"explicit hull and navigation recipes")
	for id in ship.blueprints:verify(not ship.build_cost("install",id).is_empty(),"raw recipe for "+id)
	verify(ship.build_cost("hull","",2,"parts")=={"parts":2} and not ship.set_build_payment("invalid"),"explicit alternative and invalid method")
	ship.data.parts=0
	ship.data.materials.ore=1
	var modules:int=ship.data.modules.size()
	verify(ship.preview("hull",args).contains("铁矿 1") and not ship.command("hull",args) and not ship.data.cells.has("24,4") and ship.data.materials.ore==1,"not enough ore rejects entire batch")
	ship.data.materials.ore=3
	verify(ship.preview("hull",args)=="" and ship.command("hull",args) and ship.data.materials.ore==1 and ship.data.parts==0,"pay only for new distinct cells, preview reacts immediately to new cargo")
	var install:={"x":25,"y":4,"module":"rack"}
	verify(ship.command("install",install) and ship.data.materials.ore==0 and ship.data.parts==0 and ship.data.modules.size()==modules+1,"direct raw rack without parts")
	verify(ship.restore(save_copy()) and ship.data.build_payment=="materials" and ship.data.materials.ore==0,"saved paid raw construction has no reward on load")
	var forged:=save_copy()
	forged.history.back().material_cost.ore=100
	verify(not ship.restore(forged),"reject an inflated construction refund")
	forged=save_copy()
	forged.history[0].tiles[1]=forged.history[0].tiles[0].duplicate(true)
	verify(not ship.restore(forged),"reject a duplicated paid hull tile")
	ship.set_build_payment("parts")
	verify(ship.command("undo") and ship.data.materials.ore==1 and ship.data.parts==0 and ship.data.modules.size()==modules,"undo restores exact original currency after switching modes")
	ship.data.materials.ore=Workshop.CAP
	verify(not ship.command("undo") and ship.data.cells.has("25,4"),"full hold cannot discard material refund")
	ship.data.materials.ore=1
	verify(ship.command("undo") and ship.data.materials.ore==3 and not ship.data.cells.has("25,4"),"undo charges and refunds each net tile once")
	verify(not ship.command("undo") and ship.data.materials.ore==3,"cannot repeat refund")
	verify(not ship.command("hull",args) and ship.data.materials.ore==3,"parts mode does not silently spend material")
	args.payment="materials"
	ship.data.yard_access=false
	verify(not ship.command("hull",args) and ship.data.materials.ore==3,"undocked hull is not billable")
	ship.data.yard_access=true
	verify(ship.command("hull",args) and ship.data.materials.ore==1 and ship.data.build_payment=="parts","one-off raw choice does not change preference")
	verify(ship.command("undo"),"cleanup one-off construction")
	ship.data.parts=3
	args.erase("payment")
	verify(ship.command("hull",args) and ship.data.parts==1 and ship.data.materials.ore==3,"legacy parts construction and bill unchanged")
	verify(ship.command("undo") and ship.data.parts==3,"undo legacy parts construction")
	ship.data.materials={"ore":2,"ice":0,"silica":1,"fiber":0}
	ship.set_build_payment("materials")
	verify(ship.build_cost("wall")=={"ore":1} and ship.build_cost("door")=={"ore":1,"silica":1},"structure palette lists raw hull partition and hatch prices")
	var wall:={"x":-1,"y":4}
	verify(ship.command("hull",wall) and ship.command("wall",wall),"construct bulkhead with no parts")
	verify(ship.command("door",wall) and ship.data.materials.ore==0 and ship.data.materials.silica==0 and ship.data.parts==3,"bulkhead upgrade charges only mechanism")
	verify(ship.restore(save_copy()) and ship.command("undo") and ship.data.cells["-1,4"]=="wall" and ship.data.materials.silica==1,"reloaded discounted conversion unwinds")
	verify(ship.command("undo") and ship.data.materials.ore==1 and ship.data.cells["-1,4"]=="floor","refit undo returns the correct raw material")
	verify(ship.command("door",wall) and ship.data.materials.ore==0 and ship.data.materials.silica==0,"hatch on bare deck costs both plate and mechanism")
	verify(ship.command("undo") and ship.command("undo") and ship.data.materials.ore==2 and ship.data.materials.silica==1,"all construction closes with original raw budget")

func processing() -> void:
	ship.data.materials={"ore":2,"ice":4,"silica":1,"fiber":2}
	ship.data.fuel=80.0
	ship.data.power=0.0
	ship.data.food=5
	var recipes:Array=ship.workshop_recipes()
	verify(recipes.size()==4,"four explicit selectable production recipes")
	recipes[0].inputs.ore=0
	verify(ship.workshop_recipes()[0].inputs.ore==2,"public offers cannot rewrite a recipe")
	var draft:Dictionary=ship.data.duplicate(true)
	verify(ship.preview("craft",{"recipe":"food"})=="" and ship.data==draft,"preview without consuming")
	ship.data.yard_access=false
	verify(not ship.command("craft",{"recipe":"parts"}) and ship.data.materials.ore==2 and not ship.workshop_recipes()[0].enabled,"only docked ships can use workshop")
	ship.data.yard_access=true
	var starting_parts:int=ship.data.parts
	verify(ship.command("craft",{"recipe":"parts","inputs":{},"outputs":{"parts":99}}) and ship.data.parts==starting_parts+2 and ship.data.materials.ore==0,"only model recipe sets actual bill and output")
	verify(not ship.command("craft",{"recipe":"parts"}) and ship.data.parts==starting_parts+2,"cannot repeat order without feedstock")
	verify(ship.command("craft",{"recipe":"fuel"}) and ship.data.fuel==98.0 and ship.data.materials.ice==2,"water ice refuels ship")
	verify(not ship.command("craft",{"recipe":"fuel"}) and ship.data.materials.ice==2,"full batch must fit before consuming ingredients")
	verify(ship.command("craft",{"recipe":"food"}) and ship.data.food==8 and ship.data.materials.fiber==0 and ship.data.materials.ice==1,"convert fiber and ice into rations")
	verify(ship.command("craft",{"recipe":"power"}) and ship.data.power==18.0 and ship.data.materials.ice==0 and ship.data.materials.silica==0,"produce usable electrical charge")
	verify(not ship.command("craft",{"recipe":{}}) and not ship.command("craft",{"recipe":"other"}),"reject unknown recipe or injected payload types")
	verify(ship.restore(save_copy()) and ship.data.materials==Workshop.empty_materials() and ship.data.food==8,"processed batch does not replay when restored")

func sharing() -> void:
	ship.data.materials={"ore":6,"ice":4,"silica":3,"fiber":1}
	ship.set_build_payment("materials")
	var source:String=ship.export_blueprint("自建船型")
	var blueprint:Dictionary=JSON.parse_string(source)
	verify(not blueprint.has("materials") and not blueprint.has("build_payment"),"community file contains no stock or payment preference")
	verify(ship.preview_blueprint(source).ok and ship.import_blueprint(source) and ship.data.materials=={"ore":6,"ice":4,"silica":3,"fiber":1} and ship.data.build_payment=="materials","community layout preserves raw inventory and local payment settings")
	blueprint.materials={"ore":9000}
	verify(not ship.import_blueprint(JSON.stringify(blueprint)) and ship.data.materials.ore==6,"community cannot mint ore")

extends "first_voyage_ui_test.gd"
## UI regressions for batches whose available, sealed and required amounts differ.

const FreightUI = preload("res://scripts/freight_ui.gd")

func anchor(scope:Node, id:String) -> Control:
	for control in scope.find_children("*","Control",true,false):
		if control.is_visible_in_tree() and not control.is_queued_for_deletion() and control.get_meta("freight_guidance_anchor","")==id:
			return control
	return null

func play() -> void:
	if not await begin_seeded_sandbox(3188):return
	if not await press("","freight_guidance_anchor","accept"):return
	if not expect(anchor(game.page,"sources")!=null,"both route and source choices have a visible parent"):return
	var order:Dictionary=voyage.route.data.freight
	var ship:Dictionary=voyage.model.data
	var slots:int=voyage.route.Freight.capacity(ship)
	order.aboard=2
	ship.materials.ore=3
	if not expect(FreightUI.batch_choice(voyage)=="现可送 2 铁矿，到产地再采 %d 可装满本批。"%(slots-5),"away from the producer, only actually sealed cargo can be delivered"):return
	voyage.refresh_side(true)
	await frames(3)
	if not await press("","freight_step","course_moon") or not await press("跃迁至"):return
	if not await settle(func():return voyage.route.data.dest==""):return
	order.aboard=3
	ship.materials.ore=2
	voyage.model.Medical.admit(ship,0)
	voyage.Field.manifest(voyage)
	await frames(8)
	var report:Control=game.overlay
	var batch:Label=anchor(report,"batch")
	var crew:Label=anchor(report,"crew")
	if not expect(batch!=null and batch.text=="本批可送 5 铁矿，再采 %d 可装满本批。"%(slots-5),"sum of sealed and sealable cargo in manifest"):return
	if not expect(crew!=null and crew.text.contains("2 人可缩编出勤") and crew.text.contains("1 名伤员留舰治疗"),"roster uses actual available hands and number under care"):return
	var choices:=anchor(report,"choices")
	if not expect(choices!=null and choices.get_child_count()==2,"manifest highlights actual gather and dispatch controls as one choice"):return
	if not expect(choices.get_child(0).text=="缩编采集 · 2人" and choices.get_child(1).text.begins_with("封装 2"),"only loose ore is charged by the seal button"):return
	order.delivered=28
	order.aboard=1
	ship.materials.ore=1
	await frames(40)
	if not expect(batch.text=="本批可送 2 铁矿，再采 2 可交齐运单。","short final shipment uses the outstanding order quantity"):return
	ship.materials.ore=10
	await frames(40)
	if not expect(batch.text=="本批已备齐，可送 4 铁矿。" and not choices.get_child(0).visible and choices.get_child(1).text.begins_with("封装 3"),"surplus stock stays loose and repeat gathering is hidden"):return
	game.toggle_tutorial_focus()
	await frames(40)
	if not expect(not batch.visible and not crew.visible and choices.get_child(1).is_visible_in_tree(),"hiding coaching preserves the actionable shipment"):return
	game.toggle_tutorial_focus()
	await frames(40)
	if not expect(batch.visible and crew.visible,"first-batch feedback returns in the already open window"):return
	if not await press("关闭"):return
	order.delivered=0
	order.aboard=slots
	for module in ship.modules:
		if module.id=="rack":module.broken=true
	if not expect(FreightUI.batch_choice(voyage)=="本批已备齐，可送 %d 铁矿。"%slots,"cargo already sealed stays deliverable after hold capacity falls"):return
	print("PASS first freight decisions | ",checks," assertions | manifest, roster, late batch, damaged racks and H")
	quit()

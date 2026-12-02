extends RefCounted

const FOLDER := "user://blueprints"
const SAMPLE := "res://data/blueprints/courier.json"
const LIMIT := 262144

class PlanView extends Control:
	var plan:Dictionary
	var specs:Dictionary
	const PALETTE := {"mint":"8bdec5","amber":"efbb72","steel":"9aabbd","coral":"f89783","violet":"c1a4dc"}

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO,size),Color("#101d25"))
		if plan.is_empty():return
		var bounds:=Rect2i()
		for tile in plan.cells:
			var r:=Rect2i(int(tile[0]),int(tile[1]),1,1)
			bounds=r if bounds.size==Vector2i.ZERO else bounds.merge(r)
		var scale_px:=minf((size.x-34)/bounds.size.x,(size.y-20)/bounds.size.y)
		var origin:=(size-Vector2(bounds.size)*scale_px)*0.5-Vector2(bounds.position)*scale_px
		for tile in plan.cells:
			var pos:=origin+Vector2(tile[0],tile[1])*scale_px
			var col:Color={"floor":Color("#324c53"),"wall":Color("#789193"),"door":Color("#d9a868")}[tile[2]]
			draw_rect(Rect2(pos,Vector2.ONE*maxf(1.0,scale_px-0.5)),col)
		for m in plan.modules:
			var spec:Dictionary=specs[m.id]
			var dims:=Vector2(spec.w,spec.h)
			if int(m.rot)%2:dims=Vector2(dims.y,dims.x)
			draw_rect(Rect2(origin+Vector2(m.x,m.y)*scale_px,dims*scale_px).grow(-scale_px*0.12),Color("#74b6a9"))
		for d in plan.decorations:
			var normal:Vector2={"n":Vector2.UP,"s":Vector2.DOWN,"e":Vector2.RIGHT,"w":Vector2.LEFT}[d.edge]
			var mount:=origin+(Vector2(d.x,d.y)+Vector2.ONE*0.5+normal*0.53)*scale_px
			var wing:=normal.orthogonal()*scale_px*0.48
			draw_colored_polygon(PackedVector2Array([mount+wing,mount-wing,mount+normal*maxf(2,scale_px*0.72)]),Color(PALETTE[d.color]))

func open(ui,message:String="",page_index:int=0) -> void:
	var h=ui.host
	var box=h.dialog("船体蓝图",600)
	h.paragraph(box,message if message!="" else "将当前飞船存为蓝图，也可打开其他船长分享的布局。",15,h.MINT if message!="" else h.DIM)
	var commands=h.row(box,6)
	h.expand(h.button(commands,"保存当前船体",func():save_form(ui),"teal"))
	h.expand(h.button(commands,"导入 JSON 文件",func():pick(ui,false)))
	h.expand(h.button(commands,"粘贴蓝图文本",func():paste_form(ui)))
	h.divider(box)
	h.label(box,"蓝图库",17,h.MINT)
	var sc:=ScrollContainer.new()
	sc.custom_minimum_size.y=168
	sc.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(sc)
	var list=h.stack(sc,5);h.expand(list)
	h.button(list,"内置示例   ·   青梭信使",func():open_file(ui,SAMPLE),"ghost")
	var dir:=DirAccess.open(FOLDER)
	if dir:
		var files:=Array(dir.get_files()).filter(func(file):return str(file).get_extension()=="json")
		files.reverse()
		var start:=clampi(page_index*10,0,maxi(0,files.size()-1))
		for file in files.slice(start,start+10):
			var path:=FOLDER.path_join(file)
			var source:=read_text(path)
			var entry:Variant=JSON.parse_string(source) if not source.is_empty() else null
			if entry is Dictionary and entry.get("name") is String:
				var item=h.button(list,str(entry.name),func():open_file(ui,path),"ghost")
				item.set_meta("saved_plan",true)
				item.clip_text=true;item.tooltip_text=str(entry.name)

		if files.size()>10:
			var pages=h.row(box,6)
			h.button(pages,"上一页",func():open(ui,"",page_index-1),"ghost").disabled=page_index==0
			h.spring(pages);h.label(pages,"%d / %d" % [page_index+1,ceili(files.size()/10.0)],14);h.spring(pages)
			h.button(pages,"下一页",func():open(ui,"",page_index+1),"ghost").disabled=start+10>=files.size()

func read_text(path:String) -> String:
	var f:=FileAccess.open(path,FileAccess.READ)
	if not f or f.get_length()>LIMIT:return ""
	return f.get_as_text()

func open_file(ui,path:String) -> void:
	var source:=read_text(path)
	if source.is_empty():report(ui,"无法打开蓝图","文件为空、超过 256 KiB 或没有读取权限。");return
	preview(ui,source)

func save_form(ui) -> void:
	var h=ui.host
	var box=h.dialog("保存当前船体",520)
	var name:=LineEdit.new()
	name.text="我的飞船";name.max_length=40;box.add_child(name)
	h.paragraph(box,"蓝图保存甲板、设备和外饰。给这艘船起个方便查找的名字。",15)
	h.button(box,"存入蓝图库",func():archive(ui,ui.model.export_blueprint(name.text)),"gold")
	h.button(box,"导出 JSON 文件",func():pick(ui,true,ui.model.export_blueprint(name.text)),"teal")
	h.button(box,"复制蓝图文本",func():copy_text(ui,ui.model.export_blueprint(name.text)),"ghost")

func copy_text(ui,source:String) -> void:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		report(ui,"剪贴板不可用","可以将蓝图导出为 JSON 文件。");return
	DisplayServer.clipboard_set(source)
	exported(ui,"已将蓝图复制到剪贴板。")

func archive(ui,source:String,from_ship:bool=true) -> void:
	if DirAccess.make_dir_recursive_absolute(FOLDER)!=OK:
		report(ui,"未能存入蓝图库","无法创建蓝图库目录。");return
	var path:=FOLDER.path_join("%d-%s.json" % [int(Time.get_unix_time_from_system()),source.sha256_text().left(14)])
	if not FileAccess.file_exists(path) and not write_text(path,source):
		report(ui,"未能存入蓝图库","请检查可用存储空间。");return
	if from_ship:exported(ui,"蓝图已存入本地蓝图库。")
	else:open(ui,"已收藏，可从蓝图库再次打开此布局。")

func write_text(path:String,source:String) -> bool:
	var f:=FileAccess.open(path,FileAccess.WRITE)
	if not f:return false
	f.store_string(source);f.flush()
	return f.get_error()==OK

func exported(ui,message:String) -> void:
	ui.route.record_edit("blueprint_export")
	if not ui.store():message+=" 航程进度暂未写入。请检查存储空间。"
	ui.note(message);ui.refresh_side(true)
	open(ui,message)

func paste_form(ui) -> void:
	var h=ui.host
	var box=h.dialog("粘贴蓝图文本",560)
	var input:=TextEdit.new()
	input.placeholder_text="在这里粘贴船体 JSON"
	input.custom_minimum_size.y=160;input.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	box.add_child(input)
	var buttons=h.row(box,8)
	h.expand(h.button(buttons,"从剪贴板粘贴",func():input.text=DisplayServer.clipboard_get(),"ghost"))
	h.expand(h.button(buttons,"预览布局",func():preview(ui,input.text),"gold"))

func pick(ui,saving:bool,source:String="") -> void:
	var picker:=FileDialog.new()
	picker.title="导出船体蓝图" if saving else "打开船体蓝图"
	picker.file_mode=FileDialog.FILE_MODE_SAVE_FILE if saving else FileDialog.FILE_MODE_OPEN_FILE
	picker.access=FileDialog.ACCESS_FILESYSTEM
	picker.use_native_dialog=true
	picker.add_filter("*.json","船体蓝图","application/json")
	if not saving:picker.add_filter("*","所有文件","*/*")
	if saving:picker.current_file="StarDrifter-%s.json" % Time.get_date_string_from_system()
	ui.host.add_child(picker)
	picker.file_selected.connect(func(path:String):
		picker.queue_free()
		if not saving:open_file(ui,path);return
		if write_text(path,source):exported(ui,"蓝图文件已导出。")
		else:report(ui,"导出失败","无法写入所选位置，请选择其他目录。"))
	picker.canceled.connect(picker.queue_free)
	picker.popup_centered_ratio(0.78)

func preview(ui,source:String) -> void:
	var info:Dictionary=ui.model.preview_blueprint(source)
	if not info.ok:report(ui,"无法使用此布局",str(info.error));return
	var h=ui.host
	var box=h.dialog("布局预览",568)
	var title=h.label(box,str(info.name),22,h.PAPER)
	title.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS;title.tooltip_text=str(info.name)
	var view:=PlanView.new()
	view.plan=JSON.parse_string(source);view.specs=ui.model.blueprints
	view.custom_minimum_size.y=125;box.add_child(view)
	h.paragraph(box,"%d 格船体   ·   %d 件设备   ·   %d 件外饰" % [info.cells,info.modules,info.decorations],16)
	var material_cost:String=ui.model.cost_text(info.get("materials",{}))
	h.paragraph(box,"改装消耗 %d 零件%s   /   现有 %d 零件" % [info.cost,(" + "+material_cost) if material_cost!="" else "",ui.model.data.parts],16,h.GOLD)
	h.paragraph(box,"应用后会替换当前布局并清空施工撤销记录。船员和航程保留。",14)
	var b=h.button(box,"在船内应用此布局" if ui.route.is_ship_start() else "在船坞应用此布局",func():apply_layout(ui,source),"gold")
	b.disabled=not ui.can_refit() or not info.affordable or info.build_issue!=""
	if b.disabled:
		var reason:String=info.build_issue
		if not ui.can_refit():reason="停靠已解锁的船坞后可以施工。"
		elif not info.affordable:reason=str(info.get("material_error","资源不足，补齐后可以施工。"))
		h.paragraph(box,reason,14,h.GOLD)
	elif info.get("new_modules",0)>0:
		h.paragraph(box,"%d 件新增设备将按建造技能分派给船员。"%info.new_modules,14,h.GOLD)
	var actions=h.row(box,8)
	h.expand(h.button(actions,"收藏到蓝图库",func():archive(ui,source,false),"teal"))
	h.expand(h.button(actions,"返回蓝图库",func():open(ui),"ghost"))

func apply_layout(ui,source:String) -> void:
	ui.route.sync_yard(ui.model.data)
	if not ui.model.import_blueprint(source):
		report(ui,"未能应用布局",str(ui.model.data.message));return
	ui.route.record_edit("blueprint_import")
	ui.reset_tool();ui.selected=ui.NONE;ui.selected_edge=""
	ui.note(ui.model.data.message);ui.show_tab("deck");ui.store()

func report(ui,title:String,message:String) -> void:
	var box=ui.host.dialog(title)
	ui.host.paragraph(box,message)
	ui.host.button(box,"返回蓝图库",func():open(ui),"teal")

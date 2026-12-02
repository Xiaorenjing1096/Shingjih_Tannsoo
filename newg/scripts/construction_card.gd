extends Button

const Icons = preload("res://scripts/construction_icon.gd")
const PAPER := Color("#e1ece1")
const MUTED := Color("#9bb3b1")
const MINT := Color("#9ae1c9")
const GOLD := Color("#f2c17d")
var symbol:Texture2D
var footprint:=""
var cost:Dictionary={}
var current:=false
var in_grid:=true
var selected_when:Callable

func follow_selection(test:Callable) -> void:
	selected_when=test
	add_to_group(&"deck_tool_choices")
	refresh_selection()

func refresh_selection() -> void:
	var chosen:bool=selected_when.call()
	if current==chosen:return
	current=chosen
	queue_redraw()

static func previous_focus(owner:Control) -> String:
	var button:=owner.get_viewport().gui_get_focus_owner() as Button
	return button.text if button else ""

static func keyboard_scope(box:Control,previous:String) -> void:
	var choices:Array[Button]=[]
	var target:Button
	for node in box.find_children("*","Button",true,false):
		var choice:=node as Button
		if choice.disabled:continue
		choice.focus_mode=Control.FOCUS_ALL
		choices.append(choice)
		if choice.text==previous:target=choice
		if not target and choice.has_meta("catalog_item"):target=choice
	if choices.is_empty():return
	for i in choices.size():
		var choice:=choices[i]
		choice.focus_previous=choice.get_path_to(choices[posmod(i-1,choices.size())])
		choice.focus_next=choice.get_path_to(choices[(i+1)%choices.size()])
	if not target:target=choices[0]
	_focus_if_current.call_deferred(weakref(target))

# Catalog content can change before its first layout pass has finished.
static func _focus_if_current(reference:WeakRef) -> void:
	var button:=reference.get_ref() as Button
	if not is_instance_valid(button) or button.is_queued_for_deletion() or not button.is_visible_in_tree():return
	var panel:Node
	var node:Node=button
	while node:
		if node.has_meta("dialog_title"):panel=node
		if panel and node.has_method("blocking_dialog"):
			if node.get("overlay")!=panel:return
			break
		node=node.get_parent()
	button.grab_focus()

static func add(host,parent:Control,id:String,caption:String,callback:Callable,height:int,chosen:bool=false,paint:String="mint",tile:bool=true) -> Button:
	var card:=new()
	host.button_skin(card,"teal" if chosen else "ghost")
	card.setup(id,caption,height,chosen,paint,tile)
	card.pressed.connect(func():host.activate_button(card, callback))
	host.expand(card)
	parent.add_child(card)
	return card

func setup(id:String,caption:String,height:int,chosen:bool=false,paint:String="mint",tile:bool=true) -> void:
	text=caption
	symbol=Icons.sample(id,paint)
	current=chosen
	in_grid=tile
	if tile:set_meta("catalog_item",true)
	custom_minimum_size=Vector2(62,height)
	focus_mode=Control.FOCUS_ALL
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	# Keep the standard button's accessible label, input handling and native style.
	for style in ["font_color","font_hover_color","font_pressed_color","font_disabled_color","font_hover_pressed_color","font_focus_color"]:
		add_theme_color_override(style,Color.TRANSPARENT)
	add_theme_font_size_override("font_size",13)
	clip_text=true
	tooltip_text=caption

func _draw() -> void:
	if not symbol:return
	var font:=get_theme_default_font()
	var dimmed:=Color(0.81,0.85,0.85,0.88) if disabled else Color.WHITE
	var facts:=not footprint.is_empty() or not cost.is_empty()
	var caption_px:=14 if in_grid else 13
	var info_h:=15 if facts else 0
	var floor_y:=size.y-6-info_h
	var face:=Rect2(5,4,size.x-10,floor_y-caption_px-9)
	if current and selected_when.is_valid():
		draw_rect(Rect2(Vector2.ONE,size-Vector2(2,2)),MINT.darkened(0.20),false,1.0)
	if in_grid:
		draw_rect(face,Color("#142a31") if current else Color("#101f27"))
		if current:
			draw_line(face.position+Vector2(0,5),face.position,MINT)
			draw_line(face.position,face.position+Vector2(7,0),MINT)
	_draw_sprite(symbol,face.grow(-2),dimmed)
	draw_string(font,Vector2(2,floor_y),text,HORIZONTAL_ALIGNMENT_CENTER,size.x-4,caption_px,(MINT if current else PAPER)*dimmed)
	if facts:_draw_facts(font,dimmed)
	if has_focus():
		draw_rect(Rect2(Vector2(2,2),size-Vector2(4,4)),GOLD,false,1.0)

func _draw_sprite(tex:Texture2D,region:Rect2,tone:Color) -> void:
	var native:=tex.get_size()
	var scale_by:=minf(region.size.x/native.x,region.size.y/native.y)
	if scale_by<=0:return
	var dims:=(native*scale_by).round()
	draw_texture_rect(tex,Rect2((region.get_center()-dims*0.5).round(),dims),false,tone)

func _draw_facts(font:Font,tint:Color) -> void:
	var font_px:=12
	var footprint_width:=font.get_string_size(footprint,HORIZONTAL_ALIGNMENT_LEFT,-1,font_px).x if footprint!="" else 0.0
	var width:=footprint_width
	for id in cost:
		width+=18+font.get_string_size(str(cost[id]),HORIZONTAL_ALIGNMENT_LEFT,-1,font_px).x
	if footprint!="" and not cost.is_empty():width+=4
	var x:=roundf((size.x-width)/2.0)
	var baseline:=size.y-6
	if footprint!="":
		draw_string(font,Vector2(x,baseline),footprint,HORIZONTAL_ALIGNMENT_LEFT,-1,font_px,MUTED*tint)
		x+=footprint_width+4
	for id in cost:
		var tex:=Icons.sample(str(id))
		if tex:draw_texture_rect(tex,Rect2(x,baseline-11,13,13),false,tint)
		x+=14
		var qty:=str(cost[id])
		draw_string(font,Vector2(x,baseline),qty,HORIZONTAL_ALIGNMENT_LEFT,-1,font_px,GOLD*tint)
		x+=4+font.get_string_size(qty,HORIZONTAL_ALIGNMENT_LEFT,-1,font_px).x

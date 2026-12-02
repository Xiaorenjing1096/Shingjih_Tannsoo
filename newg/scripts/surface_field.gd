extends Control

signal picked(id:String)

const Props=preload("res://scripts/surface_scenery.gd")
const CREW=preload("res://art/ship_crew.png")
const BIOMES:="res://art/surface_biomes.png"
const SITE_ART:={
	"landing":preload("res://art/field_lander.png"),"signal":preload("res://art/field_relay.png"),
	"ore":preload("res://art/field_ore.png"),"ice":preload("res://art/field_ice.png"),
	"silica":preload("res://art/field_silica.png"),"fiber":preload("res://art/field_fiber.png")}
const TINTS:=[Color("#e9a86a"),Color("#b4d79a"),Color("#83d4de")]
const GOLD:=Color("#ffcb78")
const PARKING:=[Vector2(-22,9),Vector2(-6,22),Vector2(20,8)]
var route
var selected:=""
var age:=0.0
var animation_speed:=1.0
var backdrop:Texture2D
var body:Dictionary
var pressed_at:=Vector2.ZERO

func _ready() -> void:
	clip_contents=true
	mouse_filter=Control.MOUSE_FILTER_STOP
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	if ResourceLoader.exists(BIOMES):backdrop=load(BIOMES)

func configure(expedition,_surface:bool,selection:String) -> void:
	route=expedition;selected=selection
	body=route.planet_info(route.data.port)
	queue_redraw()

func _process(delta:float) -> void:
	if not is_visible_in_tree():return
	age+=delta*animation_speed
	queue_redraw()

func unit() -> float:return clampf(minf(size.x/620.0,size.y/270.0),0.68,1.65)

func project(p:Vector2) -> Vector2:
	var pad:=Vector2(minf(28,size.x*0.06),minf(30,size.y*0.08))
	return pad+p*(size-pad*2)

func plot(id:String) -> Vector2:
	var p:Array=route.sites()[id].pos
	return project(Vector2(p[0],p[1]))

func actor_feet(index:int) -> Vector2:
	var location:Vector2=route.field_position(index)
	var offset:Vector2=PARKING[index]
	var member:Dictionary=route.Field.member(route,index)
	var patient:int=member.get("patient",-1)
	if patient>=0 and member.phase in ["rescuing","treating","carrying"]:
		var injured:Dictionary=route.Field.member(route,patient)
		var beside:Vector2=PARKING[patient]+Vector2(11,-3)
		var contact:Vector2=plot(str(injured.site))
		var approach:=clampf(1.0-project(location).distance_to(contact)/(50.0*unit()),0,1)
		offset=offset.lerp(beside,approach)
	return project(location)+offset*unit()

func _gui_input(event:InputEvent) -> void:
	if not event is InputEventMouseButton or event.button_index!=MOUSE_BUTTON_LEFT:return
	if event.pressed:
		pressed_at=event.position;return
	if pressed_at.distance_to(event.position)>9:return
	for id in route.sites():
		var label:=label_rect(id)
		var prop:=prop_rect(id)
		var test:=Rect2(plot(id)+prop.position*unit(),prop.size*unit()).grow(4*unit())
		if test.has_point(event.position) or label.has_point(event.position):
			selected=id;picked.emit(id);accept_event();return

func label_rect(id:String) -> Rect2:
	var fs:=clampi(roundi(11*unit()),11,15)
	var font:=get_theme_default_font()
	var name_text:=str(route.sites()[id].name)
	var width:=font.get_string_size(name_text,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x+14
	var p:=plot(id)
	var y:=p.y+25*unit()
	if y+fs+8>size.y-1:y=p.y-31*unit()-fs-6
	return Rect2(Vector2(clampf(p.x-width/2,2,maxf(2,size.x-width-2)),y).round(),Vector2(width,fs+6))

func _draw() -> void:
	if not route or body.is_empty():return
	var rock:=Color.from_string(body.color,Color.SADDLE_BROWN)
	if backdrop:
		var frame:=Vector2i(["craters","ice","ridges","forest"].find(body.pattern)%2,["craters","ice","ridges","forest"].find(body.pattern)/2)
		var dims:Vector2=backdrop.get_size()*0.5
		draw_texture_rect_region(backdrop,Rect2(Vector2.ZERO,size),Rect2(Vector2(frame)*dims,dims))
	else:
		draw_rect(Rect2(Vector2.ZERO,size),rock.darkened(0.59))
	draw_paths(rock)
	for id in route.sites():draw_site(id)
	draw_people()

func draw_paths(rock:Color) -> void:
	var u:=unit()
	for link in route.trails():
		var a:=plot(str(link[0]));var b:=plot(str(link[1]))
		var normal:=a.direction_to(b).orthogonal()
		var steps:=maxi(2,roundi(a.distance_to(b)/(9*u)))
		var direction:=a.direction_to(b)
		for step in range(1,steps):
			var heel:=a.lerp(b,float(step)/steps)+normal*u*(1.4 if step%2 else -1.4)
			draw_line(heel,heel+direction*2.5*u,Color(rock.darkened(0.68),0.65),2*u,true)
			draw_line(heel+normal*u,heel+normal*u+direction*2*u,Color("#e5d2b069"),u,true)
		var mid:=a.lerp(b,0.5)+normal*4*u
		draw_circle(mid,5*u,Color("#1b282edb"))
		for n in mini(int(link[2]),3):
			draw_rect(Rect2(mid+Vector2(n*2.4-(mini(int(link[2]),3)-1)*1.2-0.8,-2.2)*u,Vector2(1.7,4.4)*u),Color("#e4d19a"))

func prop_rect(id:String) -> Rect2:
	var asset:String=body.deposits[id].material if body.deposits.has(id) else id
	var tex:Texture2D=SITE_ART[asset]
	var width:=80.0 if id=="landing" else (49.0 if id=="signal" else 40.0)
	var dims:=Vector2(width,width*tex.get_height()/tex.get_width())
	return Rect2(Vector2(-dims.x*0.5,-dims.y+7),dims)

func draw_site(id:String) -> void:
	var p:=plot(id);var u:=unit()
	draw_set_transform(p.round(),0,Vector2.ONE*u)
	var asset:String=body.deposits[id].material if body.deposits.has(id) else id
	var footprint:=prop_rect(id)
	draw_texture_rect(SITE_ART[asset],footprint,false)
	if id==selected:
		var span:=footprint.size*0.5
		for dx in [-1,1]:
			for dy in [-1,1]:
				var at:=Vector2(dx*span.x,7-span.y+dy*span.y)
				draw_line(at,at-Vector2(dx*6,0),GOLD,1.5)
				draw_line(at,at-Vector2(0,dy*4),GOLD,1.5)
	draw_set_transform(Vector2.ZERO)
	var rect:=label_rect(id)
	var fs:=int(rect.size.y-6)
	draw_rect(rect,Color("#16242deb"))
	draw_rect(Rect2(rect.position,Vector2(2,rect.size.y)),GOLD if id==selected else Color.from_string(route.sites()[id].color,Color.GRAY))
	draw_string(get_theme_default_font(),rect.position+Vector2(0,fs+1),str(route.sites()[id].name),HORIZONTAL_ALIGNMENT_CENTER,rect.size.x,fs,GOLD if id==selected else Color("#e1e6d8"))

func draw_people() -> void:
	var hidden:Dictionary={}
	var walking:=["walking","stopping","rescuing","carrying","returning","winch"]
	var group:Array=route.data.team.duplicate()
	group.sort_custom(func(a,b):return actor_feet(a.index).y<actor_feet(b.index).y)
	for person in group:
		if person.phase=="carrying" and int(person.get("patient",-1))>=0:hidden[int(person.patient)]=true
	for person in group:
		var i:=int(person.index)
		if person.phase=="aboard" or person.status=="escorted" or hidden.has(i):continue
		var phase:String=person.phase
		var u:=unit()
		var p:=actor_feet(i)
		if person.target==selected and not person.path.is_empty():
			var last:=p
			for node in person.path:
				var next:Vector2=plot(node)+PARKING[i]*u
				draw_dashed_line(last,next,Color(TINTS[i],0.70),u,5*u,true,true);last=next
		draw_set_transform(p.round(),0,Vector2.ONE*u)
		if person.target==selected and person.phase not in ["idle","aboard"]:
			draw_set_transform(p.round(),0,Vector2(1.0,0.40)*u)
			draw_arc(Vector2.ZERO,12,0,TAU,24,TINTS[i],1.8,true)
			draw_set_transform(p.round(),0,Vector2.ONE*u)
		Props.bar(self,-7,0,15,2,Color("#182028a1"))
		var beat:float=age*2.6+i*0.31
		var bob:=0.0
		if phase in walking:
			bob=-absf(sin(beat*PI))*1.3
			Props.bar(self,-4 if sin(beat*PI)>0 else 2,0,3,1.5,Props.EDGE)
		if phase=="winch":
			draw_set_transform(Vector2.ZERO)
			draw_dashed_line(plot("landing"),p,Color("#f9c789"),u,5*u,true,true)
		if phase in ["injured","winch"]:
			draw_prone(p,i,u,false)
		else:
			if phase in walking:
				draw_texture_rect_region(CREW,Rect2(-8,-18+bob,16,15),Rect2(i*16,0,16,15))
				var stride:=sin(beat*PI)
				for side in 2:
					var step_y:=maxf(0,stride if side==1 else -stride)*2.7
					draw_texture_rect_region(CREW,Rect2(-8+side*8,-3-step_y,8,5),Rect2(i*16+side*8,15,8,5))
			else:draw_texture_rect_region(CREW,Rect2(-8,-18,16,20),Rect2(i*16,0,16,20))
			if phase=="working":Props.tool(self,person.job,beat,TINTS[i])
			if phase=="treating":
				Props.bar(self,4,-2,7,5,Props.LIGHT);Props.bar(self,6,-2,2,4,Color("#b86952"))
			if phase=="carrying" and int(person.get("patient",-1))>=0:
				draw_prone(p+Vector2(-12,4)*u,int(person.patient),u,true)
			if phase in ["working","treating"]:draw_meter(p,i,u,float(person.progress))
		if phase=="injured" or phase=="winch":
			draw_set_transform(p.round(),0,Vector2.ONE*u)
			Props.bar(self,-4,-17,9,3,Color("#ffab7b"));Props.bar(self,-1,-20,3,9,Color("#ffab7b"))
		draw_set_transform(Vector2.ZERO)

func draw_prone(at:Vector2,index:int,u:float,stretcher:bool) -> void:
	draw_set_transform(at.round(),0,Vector2.ONE*u)
	if stretcher:
		Props.bar(self,-12,-3,24,5,Color("#a47445"));Props.bar(self,-14,-4,28,1,Props.LIGHT)
	draw_set_transform((at-Vector2(0,4)*u).round(),PI/2,Vector2.ONE*u)
	draw_texture_rect_region(CREW,Rect2(-7,-9,14,18),Rect2(16*index,0,16,20),Color("#e0c3ae"))
	draw_set_transform(Vector2.ZERO)

func draw_meter(at:Vector2,index:int,u:float,progress:float) -> void:
	draw_set_transform(at.round(),0,Vector2.ONE*u)
	Props.bar(self,-9,-25,18,4,Props.EDGE)
	Props.bar(self,-8,-24,16*clampf(progress,0,1),2,TINTS[index])
	draw_set_transform(Vector2.ZERO)

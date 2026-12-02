extends Control
const KEEPER_TOKEN := preload("res://art/spring_keeper_token.png")

signal picked(id:String)
const E = preload("res://scripts/expedition.gd")
const PALE := Color("#d8e8df")
var route
var ground:=false
var selected:=""
var course:Array=[]
var age:=0.0
var dust:Array[Vector3]=[]
var pebbles:Array[Vector3]=[]

func configure(expedition, surface:bool, selection:String) -> void:
	route=expedition; ground=surface; selected=selection
	queue_redraw()

func _ready() -> void:
	clip_contents=true
	mouse_filter=Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	var rng:=RandomNumberGenerator.new()
	rng.seed=146302
	for i in 160: dust.append(Vector3(rng.randf(),rng.randf(),rng.randf()))
	for i in 565: pebbles.append(Vector3(rng.randf(),rng.randf(),rng.randf()))

func _process(delta:float) -> void:
	age+=delta
	queue_redraw()

func plot(id:String) -> Vector2:
	var info:Dictionary=route.sites()[id] if ground else route.ports()[id]
	var margin:=Vector2(24,27)
	return margin+Vector2(info.pos[0],info.pos[1])*(size-2*margin)

func node_label_rect(id:String) -> Rect2:
	var nodes:Dictionary=route.sites() if ground else route.ports()
	var fs:=clampi(roundi(size.y/30),14,19)
	var extent:=Vector2(get_theme_default_font().get_string_size(nodes[id].name,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x+10,fs+7)
	var point:=plot(id)
	var top:=point.y+26
	if top+extent.y>size.y-2:top=point.y-24-extent.y
	return Rect2(Vector2(clampf(point.x-extent.x/2,2,maxf(2,size.x-extent.x-2)),maxf(2,top)).round(),extent)

func _gui_input(event:InputEvent) -> void:
	if not event is InputEventMouseButton or event.button_index!=MOUSE_BUTTON_LEFT or not event.pressed: return
	var nodes:Dictionary=route.sites() if ground else route.ports()
	var nearest:=""
	var distance:=35.0
	var label_id:=""
	for id in nodes:
		var gap:float=event.position.distance_to(plot(id))
		if gap<distance:nearest=id;distance=gap
		if node_label_rect(id).has_point(event.position):label_id=id
	var hit:=nearest if distance<20 or label_id=="" else label_id
	if hit!="":
		selected=hit;picked.emit(hit);accept_event()

func _draw() -> void:
	if route==null: return
	if ground: draw_terrain()
	else: draw_space()
	var edges:Array=route.trails() if ground else route.links()
	var nodes:Dictionary=route.sites() if ground else route.ports()
	var current:String=route.data.site if ground else route.data.port
	for link in edges:
		var a:=plot(link[0]); var b:=plot(link[1])
		var live:bool=current in [link[0],link[1]]
		var tone:=Color("#9bb4a3") if ground else Color("#668b88")
		var first:=course.find(link[0])
		var second:=course.find(link[1])
		if not ground and first>=0 and second>=0 and absi(first-second)==1:
			var tint:=Color("#f0bf72")
			var dir:=a.direction_to(b) if first<second else b.direction_to(a)
			var tip:=a.lerp(b,0.73)
			draw_line(a,b,tint,2.5,true)
			draw_colored_polygon(PackedVector2Array([tip+dir*6,tip-dir*4+dir.orthogonal()*4,tip-dir*4-dir.orthogonal()*4]),tint)
		else:draw_dashed_line(a,b,Color(tone,0.95 if live else 0.45),1.8,6,true,true)
		var mid:Vector2=a.lerp(b,0.48)
		var text:=str(link[2] if ground else route.cost(link[0],link[1]))+(" 格" if ground else "%")
		var width:=get_theme_default_font().get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
		draw_rect(Rect2(mid-Vector2(width/2+4,9),Vector2(width+8,18)),Color("#19282b"))
		draw_string(get_theme_default_font(),mid+Vector2(-width/2,5),text,HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color("#c3d2be"))
	for id in nodes:
		var p:=plot(id)
		var tone:=Color.from_string(nodes[id].color,PALE)
		if ground: ground_marker(p,id,tone)
		else: star_marker(p,id,tone)
		if id==selected:
			for corner in [Vector2(-1,-1),Vector2(1,-1),Vector2(-1,1),Vector2(1,1)]:
				var q:Vector2=p+corner*22
				draw_line(q,q-Vector2(7*corner.x,0),Color("#f4ca72"),2)
				draw_line(q,q-Vector2(0,7*corner.y),Color("#f4ca72"),2)
		if id==current:
			draw_arc(p,25+sin(age*2)*1.5,0,TAU,50,Color("#92debc"),1.2,true)
		if not ground and route.data.get("yards",{}).has(id):
			var d:=p+Vector2(17,-19)
			draw_rect(Rect2(d-Vector2(7,6),Vector2(14,12)),Color("#1c3434"))
			draw_polyline(PackedVector2Array([d+Vector2(-4,-4),d+Vector2(-4,3),d+Vector2(4,3),d+Vector2(4,-4)]),Color("#f4c374"),2)
		var name_text:=str(nodes[id].name)
		var fs:=clampi(roundi(size.y/30),14,19)
		var label:=node_label_rect(id)
		draw_rect(label,Color("#142226e8"))
		draw_string(get_theme_default_font(),label.position+Vector2(5,fs),name_text,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,PALE)
	if not ground and route.data.dest!="":
		var t:=1.0-float(route.data.flight)/maxf(0.01,float(route.data.duration))
		var start:=plot(current); var end:=plot(route.data.dest)
		if route.data.get("sector_to","")!="":
			var src:PackedStringArray=str(route.data.sector).split(",")
			var dst:PackedStringArray=str(route.data.sector_to).split(",")
			var heading:=Vector2(int(dst[0])-int(src[0]),int(dst[1])-int(src[1]))
			end=start+heading*minf(size.x,size.y)*0.6
		var at:=start.lerp(end,t); var dir:=start.direction_to(end)
		draw_colored_polygon(PackedVector2Array([at+dir*8,at-dir*5+dir.orthogonal()*4,at-dir*3,at-dir*5-dir.orthogonal()*4]),Color("#ffd38c"))

func draw_space() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("#0d1a24"))
	var center:=size*Vector2(0.65,0.49)
	var nebula:=Color.from_string(route.ports().planet.color,PALE).darkened(0.57)
	for i in range(12,0,-1):
		draw_circle(center,size.y*(0.13+i*0.042),Color("#11202b").lerp(nebula,float(13-i)/36))
	for s in dust:
		draw_rect(Rect2(Vector2(s.x,s.y)*size,Vector2.ONE*(1+int(s.z*2))),Color(0.7,0.85,0.79,0.3+s.z*0.55))
	for n in [0.21,0.38,0.58,0.83]:
		draw_arc(center,size.y*n,-2.9,2.5,90,Color("#47707452"),1,true)

func draw_terrain() -> void:
	var body:Dictionary=route.planet_info(route.data.port)
	var rock:=Color.from_string(body.color,PALE).darkened(0.40)
	var phase:float=body.phase
	draw_rect(Rect2(Vector2.ZERO,size),rock)
	for k in 11:
		var band:=PackedVector2Array()
		for j in 65:
			var u:=j/64.0
			var y:float=k*0.105+0.1*sin(u*7+k*0.42+phase)+0.052*sin(u*17+k*0.27+phase)
			band.append(Vector2(u*size.x,roundi(y*size.y/3.0)*3))
		var points:=band.duplicate()
		points.append(Vector2(size.x,size.y*1.6)); points.append(Vector2(0,size.y*1.6))
		draw_colored_polygon(points,rock.lerp(Color("#414b48"),k/11.0))
		draw_polyline(band,Color("#d4aa762e"),2)
	for s in pebbles:
		var at:=Vector2(s.x,s.y)*size
		draw_rect(Rect2(at,Vector2(3+s.z*5,2)),Color("#b5956358") if s.z<0.5 else Color("#303f3d50"))
	for k in 26:
		var point:Vector3=pebbles[k]
		var at:=size*Vector2(fposmod(point.x+phase*0.1,1.0),point.y)
		var unit:=size.y*(0.007+point.z*0.019)
		match str(body.pattern):
			"craters":
				draw_set_transform(at,0,Vector2(1.6,0.64))
				draw_circle(Vector2.ZERO,unit*1.6,rock.darkened(0.31))
				draw_arc(Vector2.ZERO,unit*1.6,-2.8,-0.25,16,rock.lightened(0.14),1.8,true)
				draw_set_transform(Vector2.ZERO)
			"ice":
				draw_polyline(PackedVector2Array([at-Vector2(3.5*unit,unit),at,at+Vector2(unit,-unit),at+Vector2(3.4*unit,unit)]),Color("#a6dae184"),1.5,true)
			"ridges":
				for blade in 3:
					var p:=at+Vector2(blade*unit,0)
					draw_colored_polygon(PackedVector2Array([p,p+Vector2(unit*0.2,-unit*(1.3+blade*0.45)),p+Vector2(0.8*unit,2)]),rock.lightened(0.11+blade*0.035))
			"forest":
				for j in 4:
					var p:=at+Vector2.from_angle(j*1.5+phase)*unit*0.85
					draw_circle(p,unit*(0.8-j*0.12),rock.darkened(0.25-j*0.05))
					draw_arc(p,unit*(0.8-j*0.12),-2.8,-0.4,10,rock.lightened(0.17),1.1,true)

func ground_marker(p:Vector2,id:String,c:Color) -> void:
	draw_circle(p,14,Color("#283635"))
	match id:
		"landing":
			draw_colored_polygon(PackedVector2Array([p+Vector2(0,-13),p+Vector2(10,8),p+Vector2(3,5),p+Vector2(-9,9)]),c)
		"vein":
			for k in 3:
				var q:=p+Vector2(k*6-7,3-k%2*4)
				draw_colored_polygon(PackedVector2Array([q+Vector2(0,-12),q+Vector2(4,-6),q+Vector2(2,8),q+Vector2(-3,5)]),c.lightened(k*0.09))
		"spring":
			if route.data.port=="planet":draw_texture_rect(KEEPER_TOKEN,Rect2((p-Vector2(13,15)).round(),Vector2(26,26)),false)
			for k in 2:
				var y:=6+k*5
				draw_polyline(PackedVector2Array([p+Vector2(-11,y),p+Vector2(-6,y+2),p+Vector2(2,y+3),p+Vector2(10,y)]),c,2)
		"signal":
			draw_line(p+Vector2(0,-3),p+Vector2(0,10),c,2)
			for k in 2:
				draw_arc(p+Vector2(0,-2),6+k*5,-2.6,-0.5,13,c,1.7,true)
			draw_circle(p,2.5,c)
		"ridge":
			draw_polyline(PackedVector2Array([p+Vector2(-12,8),p+Vector2(-3,-9),p+Vector2(1,-1),p+Vector2(5,-5),p+Vector2(12,8)]),c,3)

func star_marker(p:Vector2,id:String,c:Color) -> void:
	if id in ["planet","moon","grove"]:
		var r:=17 if id=="planet" else 10 if id=="moon" else 11
		for y in range(-r,r+1,2):
			var dx:=floori(sqrt(maxf(0,r*r-y*y))/2)*2
			var stripe:float=0.12+0.12*sin(y*0.48)+float(y+r)/(2*r)*0.21
			draw_rect(Rect2(p+Vector2(-dx,y),Vector2(maxi(1,dx*2),2)),c.darkened(stripe))
			draw_rect(Rect2(p+Vector2(-dx,y),Vector2(maxf(1,dx*0.5),2)),c.lightened(0.05))
		if id=="planet": draw_arc(p,21,-0.8,1.64,24,c.darkened(0.15),1.5,true)
		if id=="moon":
			draw_circle(p+Vector2(2,-3),2.6,c.darkened(0.54))
			draw_circle(p+Vector2(-4,2),1.9,c.darkened(0.45))
			draw_arc(p,14,0.25,2.55,18,c.lightened(0.12),1.5,true)
	elif id=="anomaly":
		for ring in 3:
			var radius:=5+ring*4
			draw_arc(p,radius,age*0.32+ring*1.5,age*0.32+ring*1.5+4.2,20,c.darkened(ring*0.13),2,true)
		draw_circle(p,2.5,c.lightened(0.3))
	elif id=="origin":
		draw_arc(p,7,0,TAU,24,c,1.5,true)
		for direction in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
			draw_line(p+direction*9,p+direction*13,c,1.5,true)
	elif id=="wreck":
		for i in 8:
			var offset:=Vector2.from_angle(i*1.72)*(3+i*1.8)
			draw_rect(Rect2(p+offset,Vector2(3+i%5,3+i%3)),c.darkened((i%4)/8.0))
	else:
		draw_rect(Rect2(p-Vector2(6,6),Vector2(12,12)),c.darkened(0.20))
		draw_rect(Rect2(p-Vector2(3,3),Vector2(6,6)),c.lightened(0.25))
		for side in [-1,1]:
			draw_line(p,p+Vector2(side*15,0),c,2)
			draw_rect(Rect2(p+Vector2(side*15-3,-7),Vector2(6,14)),c.darkened(0.28))
		if id=="relay": draw_arc(p,13,-2.7,-0.45,18,c,2)

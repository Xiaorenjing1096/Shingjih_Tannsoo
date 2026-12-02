extends Control

var points: Array = []
var age := 0.0
var menu := true
var warp := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rng := RandomNumberGenerator.new()
	rng.seed = 1891463
	for i in 175:
		points.append([Vector2(rng.randf(), rng.randf()), rng.randf(), rng.randf()*TAU])

func _process(delta: float) -> void:
	age += delta
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size), Color("#0d141b"))
	var horizon := Vector2(size.x * 0.78, size.y * 0.55)
	for i in range(18,0,-1):
		var t := float(18-i)/17.0
		var shade := Color("#101923").lerp(Color("#1c3238"), t*t)
		draw_circle(horizon, size.x*(0.1+i*0.035), shade)
	for p in points:
		var pos: Vector2 = (p[0] as Vector2)*size
		var power: float = 0.35+float(p[1])*0.46+0.12*sin(age*0.8+float(p[2]))
		var c := Color(0.72,0.83,0.76,power)
		if warp>0.01:
			var stretch:float=(15+float(p[1])*78)*warp
			draw_line(pos,pos+Vector2(stretch,0),Color(c,0.55),1)
		draw_rect(Rect2(pos.floor(),Vector2(2,2) if float(p[1])>0.75 else Vector2.ONE),c)
		if float(p[1])>0.962:
			draw_line(pos-Vector2(3,0),pos+Vector2(4,0),Color(c,0.36))
			draw_line(pos-Vector2(0,3),pos+Vector2(0,4),Color(c,0.36))
	if menu:
		for radius in [0.28,0.42,0.63]:
			draw_arc(horizon, size.y*radius, -2.62, 1.53, 112, Color("#6ba69a20"),1,true)
		for i in 34:
			var phi := -2.62+i*0.121
			var out := Vector2.from_angle(phi)
			var r := size.y*0.42
			draw_line(horizon+out*r,horizon+out*(r+(7 if i%5==0 else 3)),Color("#84bba146"))

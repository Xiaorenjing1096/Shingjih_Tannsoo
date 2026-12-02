extends RefCounted
## Animated hand tools and suit instrumentation.

const EDGE:=Color("#17262c")

const LIGHT:=Color("#c9c7b4")
const AMBER:=Color("#e5ab5f")
const AQUA:=Color("#81ddce")

static func bar(c:Control,x:float,y:float,w:float,h:float,color:Color) -> void:
	c.draw_rect(Rect2(x,y,w,h),color)

static func tool(c:Control,job:String,pulse:float,color:Color) -> void:
	var hand:=Vector2(4,-8)
	if job in ["survey","support","map"]:
		bar(c,5,-13,6,5,EDGE);bar(c,6,-12,4,2,AQUA)
		c.draw_arc(Vector2(11,-11),2.0+fposmod(pulse,1.0)*7,-0.9,0.7,7,Color(AQUA,0.8-fposmod(pulse,1.0)*0.75),1)
	elif job in ["salvage","gather"]:
		var tip:=hand+Vector2.from_angle(-1.5+(1-cos(pulse*TAU))*0.92)*9
		c.draw_line(hand,tip,color,2)
		c.draw_line(tip-Vector2(3,-1),tip+Vector2(3,-1),LIGHT,2)
		if fposmod(pulse,1.0)>0.43 and fposmod(pulse,1.0)<0.60:
			bar(c,15,-5,2,2,AMBER);bar(c,12,-9,1,1,LIGHT)

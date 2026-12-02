extends RefCounted
## Walking uses grid coordinates. Visual separation uses the boards' native pixels.

const STEPS := [Vector2i.RIGHT,Vector2i.LEFT,Vector2i.UP,Vector2i.DOWN]
const PASS_SPEED := 0.52

static func _position(person:Dictionary,prologue:bool) -> Vector2:
	return Vector2(person.wx,person.wy) if prologue else Vector2(person.x,person.y)

static func _waypoint(step:Array) -> Vector2i:
	return Vector2i(int(step[0]),int(step[1]))

static func _absent_indices(away:Variant) -> Array:
	if away is Array:return away
	return [int(away)] if int(away)>=0 else []

static func route(people:Array,walker:int,targets:Dictionary,can_cross:Callable,prologue:bool,away:Variant=-1,nearby_goal:bool=false) -> Variant:
	if targets.is_empty():return null
	var start:=_position(people[walker],prologue)
	var occupied:Dictionary={}
	var claimed:Dictionary={}
	var absent:=_absent_indices(away)
	for i in people.size():
		if i==walker or i in absent:continue
		var person:Dictionary=people[i]
		var standing:=Vector2i(_position(person,prologue).round())
		var path:Array=person.route if prologue else person.path
		var destination:=standing if path.is_empty() else _waypoint(path.back())
		occupied[standing]=true
		occupied[destination]=true
		claimed[destination]=true
		for n in mini(2,path.size()):occupied[_waypoint(path[n])]=true
	var preferred:=targets.duplicate()
	for cell in claimed:preferred.erase(cell)
	# An explicit order to a colleague's final position can use an adjacent
	# standing spot. Room jobs already provide their own usable work positions.
	if nearby_goal and preferred.is_empty() and targets.size()==1:
		var requested:Vector2i=targets.keys()[0]
		for dir:Vector2i in STEPS:
			var beside:=requested+dir
			if not claimed.has(beside) and can_cross.call(requested,beside):
				preferred[beside]=true
	if not preferred.is_empty():
		var result:Variant=_search(start,preferred,occupied,can_cross)
		if result!=null:return result
		if not occupied.is_empty():
			result=_search(start,preferred,{},can_cross)
			if result!=null:return result
		if preferred==targets:return null
	# Someone standing in a doorway must never make an otherwise valid task
	# unreachable. One-cell work sites can be shared as a last resort.
	return _search(start,targets,{},can_cross)

static func _search(position:Vector2,targets:Dictionary,avoid:Dictionary,can_cross:Callable) -> Variant:
	var start:=Vector2i(position.round())
	var previous:={start:start}
	var queue:Array[Vector2i]=[start]
	var read:=0
	while read<queue.size():
		var cell:=queue[read]
		read+=1
		if targets.has(cell):
			var result:Array=[]
			while cell!=start:
				result.append([cell.x,cell.y])
				cell=previous[cell]
			result.reverse()
			align_departure(result,position)
			return result
		for dir:Vector2i in STEPS:
			var next:=cell+dir
			if not previous.has(next) and not avoid.has(next) and can_cross.call(cell,next):
				previous[next]=cell
				queue.append(next)
	return null

static func align_departure(path:Array,position:Vector2) -> void:
	var center:=Vector2i(position.round())
	if position.is_equal_approx(Vector2(center)):return
	if not path.is_empty():
		var next:=_waypoint(path[0])
		if is_equal_approx(position.x,float(next.x)) or is_equal_approx(position.y,float(next.y)):return
	# A replacement order can start halfway along an edge. Reach the nearby
	# cell center before taking the first turn of the new path.
	path.push_front([center.x,center.y])

static func prepare_step(people:Array,can_cross:Callable,prologue:bool,away:Variant=-1) -> PackedFloat32Array:
	var result:=PackedFloat32Array()
	result.resize(people.size());result.fill(1.0)
	var directions:Array[Vector2]=[]
	var positions:Array[Vector2]=[]
	var absent:=_absent_indices(away)
	for i in people.size():
		var pos:=_position(people[i],prologue)
		positions.append(pos)
		var heading:=Vector2.ZERO
		if i not in absent and people[i].hp>0:
			var path:Array=people[i].route if prologue else people[i].path
			for step:Array in path:
				var delta:=Vector2(_waypoint(step))-pos
				if delta.length_squared()>0.0001:
					heading=delta.normalized()
					break
		directions.append(heading)
	for i in people.size():
		for j in range(i+1,people.size()):
			var heading:=directions[i]
			if heading.dot(directions[j])> -0.9:continue
			var separation:=positions[j]-positions[i]
			var gap:=separation.dot(heading)
			if gap< -0.01 or gap>1.8 or absf(separation.cross(heading))>0.35:continue
			var side:=Vector2i.DOWN if absf(heading.x)>0.7 else Vector2i.RIGHT
			var a:=Vector2i(positions[i].round())
			var b:=Vector2i(positions[j].round())
			if a.x!=b.x and a.y!=b.y:continue
			if a==b:b=a+(Vector2i(signi(roundi(heading.x)),0) if side==Vector2i.DOWN else Vector2i(0,signi(roundi(heading.y))))
			var passed_aside:=false
			for offset:Vector2i in [side,-side]:
				if can_cross.call(a,a+offset) and can_cross.call(b,b+offset):
					var from:=a+offset
					var destination:=b+offset
					var forward:=Vector2i(signi(b.x-a.x),signi(b.y-a.y))
					while from!=destination:
						if not can_cross.call(from,from+forward):break
						from+=forward
					if from!=destination:continue
					if _step_aside(people,j,positions[j],directions[j],offset,can_cross,prologue,absent):
						directions[j]=Vector2.ZERO
						passed_aside=true
						break
					if _step_aside(people,i,positions[i],directions[i],offset,can_cross,prologue,absent):
						directions[i]=Vector2.ZERO
						passed_aside=true
						break
			if not passed_aside:
				result[i]=PASS_SPEED
				result[j]=PASS_SPEED
	return result

static func _step_aside(people:Array,yielding:int,pos:Vector2,heading:Vector2,side:Vector2i,can_cross:Callable,prologue:bool,absent:Array) -> bool:
	var path:Array=people[yielding].route if prologue else people[yielding].path
	if path.is_empty():return false
	var anchor:=Vector2i(pos.round())
	var index:=0
	var prefix:Array=[]
	# Complete a partly travelled edge before turning. Only insert orthogonal
	# steps and preserve the original destination and remaining orders.
	if pos.distance_squared_to(Vector2(anchor))>0.0001:
		anchor=_waypoint(path[0]);index=1
		prefix.append(path[0])
	var axis:=Vector2i(heading.round())
	if abs(axis.x)+abs(axis.y)!=1:return false
	var busy:Dictionary={}
	for i in people.size():
		if i!=yielding and i not in absent:busy[Vector2i(_position(people[i],prologue).round())]=true
	if busy.has(anchor+side) or not can_cross.call(anchor,anchor+side):return false
	prefix.append([anchor.x+side.x,anchor.y+side.y])
	var cursor:=anchor
	while index<path.size() and index<4:
		var next:=_waypoint(path[index])
		if next!=cursor+axis or busy.has(next+side) or not can_cross.call(cursor+side,next+side):break
		prefix.append([next.x+side.x,next.y+side.y])
		cursor=next;index+=1
	if cursor==anchor or not can_cross.call(cursor+side,cursor):return false
	prefix.append([cursor.x,cursor.y])
	var rerouted:=prefix+path.slice(index)
	if prologue:people[yielding].route=rerouted
	else:people[yielding].path=rerouted
	return true

static func display_positions(feet:Array[Vector2],away:Variant=-1) -> Array[Vector2]:
	var output:Array[Vector2]=feet.duplicate()
	var absent:=_absent_indices(away)
	# Choose a small diagonal fan for coincident positions, including a
	# stretcher escort. A gentle lateral bias keeps crossing sprites distinct.
	for i in feet.size():
		if i in absent:continue
		for j in range(i+1,feet.size()):
			if j in absent:continue
			var delta:=feet[j]-feet[i]
			var span:=delta.length()
			if span>=11:continue
			var direction:=delta+Vector2(0.8,2.5) if span>0.15 else Vector2(1,0.32 if (i+j)%2 else -0.32)
			if direction.length_squared()<0.001:direction=Vector2.RIGHT
			if direction.dot(delta)<0:direction=delta.orthogonal()
			var shift:=direction.normalized()*(11-span)*0.5
			output[i]-=shift
			output[j]+=shift
	for i in feet.size():
		output[i]=feet[i]+(output[i]-feet[i]).limit_length(7.5)
	return output

static func hit(positions:Array[Vector2],at:Vector2,radius:float,away:Variant=-1) -> int:
	var chosen:=-1
	var distance:=radius
	var absent:=_absent_indices(away)
	for i in positions.size():
		if i in absent:continue
		var next:=at.distance_to(positions[i]-Vector2(0,4))
		if next<distance:
			chosen=i;distance=next
	return chosen

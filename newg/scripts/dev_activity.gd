extends RefCounted
## Development-only JSON Lines trace. Observational: a failed write never changes gameplay.

const DIRECTORY := "user://dev_activity"
const SEGMENT_BYTES := 2 * 1024 * 1024
static var file:FileAccess
static var session := ""
static var sequence := 0
static var part := 1
static var scope:Array[int] = []
static var snapshot := Callable()

static func start(context:Callable) -> void:
	if not OS.is_debug_build():
		return
	if file != null:
		close()
	if DirAccess.make_dir_recursive_absolute(DIRECTORY) != OK:
		push_warning("Development activity directory unavailable")
		return
	var utc := Time.get_datetime_string_from_system(true).replace(":", "-")
	session = "%s-%d-%s" % [utc, OS.get_process_id(), Crypto.new().generate_random_bytes(4).hex_encode()]
	file = FileAccess.open(DIRECTORY.path_join(session + ".jsonl"), FileAccess.WRITE)
	if file == null:
		push_warning("Development activity file unavailable")
		return
	sequence = 0
	part = 1
	scope.clear()
	snapshot = context
	_write("session", "start", {"version":ProjectSettings.get_setting("application/config/version", ""), "platform":OS.get_name(), "engine":Engine.get_version_info().string})

static func close() -> void:
	if file != null:
		_write("session", "end", {})
		file = null
	snapshot = Callable()
	scope.clear()

static func current_action() -> int:
	return 0 if scope.is_empty() else scope.back()

static func begin(name:String, details:Dictionary = {}) -> int:
	if file == null:
		return 0
	var action_id := sequence + 1
	scope.push_back(action_id)
	_write("action", name, details)
	return action_id

static func finish(name:String, details:Dictionary = {}) -> void:
	if scope.is_empty():
		return
	_write("result", name, details)
	if not scope.is_empty():scope.pop_back()

static func interact(name:String, details:Dictionary, callback:Callable) -> void:
	begin(name, details)
	callback.call()
	finish(name)

static func event(name:String, details:Dictionary = {}, cause:int = 0) -> void:
	if file != null:
		_write("effect", name, details, cause)

static func _write(kind:String, name:String, details:Dictionary, cause:int = 0) -> void:
	if file.get_position() >= SEGMENT_BYTES:
		part += 1
		var next_path := DIRECTORY.path_join("%s-part%04d.jsonl" % [session, part])
		file = FileAccess.open(next_path, FileAccess.WRITE)
		if file == null:
			scope.clear()
			push_warning("Development activity segment unavailable")
			return
	sequence += 1
	var record := {
		"schema":1, "session":session, "part":part, "seq":sequence, "utc":Time.get_datetime_string_from_system(true) + "Z",
		"tick_ms":Time.get_ticks_msec(), "kind":kind, "event":name,
		"action":cause if cause > 0 else current_action(), "data":details
	}
	if scope.size() > 1 and cause == 0:
		record["parent"] = scope[scope.size() - 2]
	if snapshot.is_valid():
		record["view"] = snapshot.call()
	file.store_line(JSON.stringify(record))
	file.flush()
	if file.get_error() != OK:
		file = null
		scope.clear()
		push_warning("Development activity write failed")

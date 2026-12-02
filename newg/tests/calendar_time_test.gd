extends "res://tests/first_voyage_ui_test.gd"

const Calendar = preload("res://scripts/game_calendar.gd")
const VoyageUI = preload("res://scripts/voyage_ui.gd")
const Expedition = preload("res://scripts/expedition.gd")
const Sim = preload("res://scripts/sim.gd")

func play() -> void:
	var initial: float = Calendar.START_SECONDS
	var one_day: float = Calendar.advance(initial,1200.0,1.0)
	var next_day: Dictionary = Calendar.parts(one_day)
	if not expect(next_day.day == 2 and next_day.hour == 6,"24 game hours take 20 real minutes at 1x"): return
	var month_plus: Dictionary = Calendar.parts(Calendar.advance(initial,1200.0*30.0,1.0))
	if not expect(month_plus.month == 2 and month_plus.day == 1,"every month has exactly 30 days"): return
	var year_plus: Dictionary = Calendar.parts(Calendar.advance(initial,1200.0*360.0,1.0))
	if not expect(year_plus.year == 3001 and year_plus.month == 1 and year_plus.day == 1,"generation calendar starts at 3000 and has exactly 12 months"): return

	var source = Sim.new()
	source.reset()
	var ui = VoyageUI.new(null)
	if not expect(ui.model.from_prologue(source),"fitted ship data created"): return
	ui.route = Expedition.new()
	ui.route.start(ui.model.data,"free_sandbox",3188)
	ui.model.configure_blank_start()
	ui.model.data.time_started = false
	ui.model.data.paused = true
	ui.model.data.calendar_seconds = initial
	ui.model.data.setup = {"resources_seen":false,"refit_seen":false,"deck_built":false}
	var ship_time: float = ui.route.data.ship_time
	ui.advance_free_clock(5.0)
	if not expect(ui.route.data.ship_time == ship_time and ui.model.data.calendar_seconds == initial,"clock stays frozen during outfitting"): return
	if not expect(not ui.model.command("start_time") and ui.model.time_ready_reason() != "","preflight rejects an incomplete briefing"): return
	ui.model.mark_setup("refit_seen")
	if not expect(ui.model.command("hull",{"x":0,"y":0,"w":7,"h":4}),"empty start accepts a first deck"): return
	for x in [1,3,5]:
		if not expect(ui.model.command("install",{"module":"bed","x":x,"y":0,"rot":0}),"stocked bed can be placed during preflight"): return
	if not expect(ui.model.command("start_time") and ui.model.data.time_started and not ui.model.data.paused,"completed briefing starts time"): return
	ui.advance_free_clock(1.0)
	if not expect(is_equal_approx(ui.model.data.calendar_seconds,initial+72.0) and absf(ui.route.data.ship_time-1.0)<0.0001,"one real second advances one game minute at 1x"): return
	ui.model.data.paused = true
	var frozen: float = ui.model.data.calendar_seconds
	ui.advance_free_clock(10.0)
	if not expect(is_equal_approx(ui.model.data.calendar_seconds,frozen),"pause freezes the calendar"): return
	var restored = VoyageUI.new(null)
	if not expect(restored.model.restore(JSON.parse_string(JSON.stringify(ui.model.data))) and restored.model.data.time_started and is_equal_approx(float(restored.model.data.calendar_seconds),frozen),"calendar and time gate survive reload"): return
	print("PASS story calendar | ",Calendar.compact(frozen)," | ",checks," assertions")
	quit()

extends RefCounted

const PAGES := [
	{
		"eyebrow": "世代 3000 年  ·  远徙之后",
		"title": "人类已经走得足够远",
		"body": "地球文明早已跨过母星的海岸。世代船、轨道城与休眠移民把人类送往星图之外。后来，社会不再只围着一颗恒星运转，而是沿着无数航路散成微小的灯火。",
		"note": "没有人记得第一艘远航船离港时的天气。只有航线仍在被后来者一遍遍改写。"
	},
	{
		"eyebrow": "无名航标  ·  信号重复 37 次",
		"title": "你在一段丢失的航迹尽头醒来",
		"body": "远征船在跃迁末端失去了导航记录。通讯阵列只捕获到一段无法翻译的古老信号。三名船员从休眠舱醒来，面前是一艘足以维生的空壳飞船，以及一整套尚未使用的建造材料。",
		"note": "没有救援舰队，没有返航坐标，也没有人为这段旅程写好的命令。"
	},
	{
		"eyebrow": "记录者  ·  尚未命名",
		"title": "这不是一段被安排好的故事",
		"body": "你选择飞向哪里、救下谁、放弃什么，以及把这艘船改造成什么样子，都会成为它真实的历史。也许你会成为拓荒者、商人、救援者，或者一个被后人误读的传说。",
		"note": "每一次启航都会改变下一段故事。"
	}
]

var host
var on_finished: Callable
var page_index := 0

func _init(screen, finished: Callable) -> void:
	host = screen
	on_finished = finished

func open() -> void:
	page_index = 0
	render()

func render() -> void:
	var base: VBoxContainer = host.reset_page("story")
	var head: HBoxContainer = host.header(base, "远航档案")
	host.spring(head)
	var skip: Button = host.button(head, "跳过序言", finish, "ghost", 34)
	skip.set_meta("opening_skip", true)
	host.divider(base)
	host.spring(base, true)

	var center: CenterContainer = CenterContainer.new()
	base.add_child(center)
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var card: PanelContainer = host.panel(center, Color("#13242bf0"), Color("#42615d"), 42, 32)
	card.custom_minimum_size = Vector2(760, 330)
	var body: VBoxContainer = host.stack(card, 14)

	var marker: HBoxContainer = host.row(body, 11)
	host.icon(marker, "signal" if page_index == 1 else "star", 24, host.GOLD if page_index < 2 else host.MINT)
	host.label(marker, str(PAGES[page_index].eyebrow), 14, host.GOLD if page_index < 2 else host.MINT, true)
	host.spring(marker)
	host.label(marker, "%d / %d" % [page_index + 1, PAGES.size()], 13, host.DIM, true)

	var title: Label = host.label(body, str(PAGES[page_index].title), 38, host.PAPER)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	host.divider(body)
	var story: Label = host.paragraph(body, str(PAGES[page_index].body), 19, host.DIM)
	story.custom_minimum_size.y = 110
	var quote: PanelContainer = host.panel(body, Color("#0d1a20cc"), host.LINE, 14, 9)
	host.paragraph(quote, str(PAGES[page_index].note), 14, host.MINT)

	var actions: HBoxContainer = host.row(body, 10)
	host.spring(actions)
	if page_index > 0:
		var previous: Button = host.button(actions, "上一步", back, "ghost", 42)
		previous.set_meta("opening_back", true)
	var next_label := "唤醒船员" if page_index == PAGES.size() - 1 else "继续"
	var next: Button = host.button(actions, next_label, next_page, "gold", 44)
	next.custom_minimum_size.x = 148
	next.set_meta("opening_continue", true)

	host.spring(base, true)
	var foot: HBoxContainer = host.row(base, 8)
	host.icon(foot, "clock", 16, host.MUTED)
	host.label(foot, "远航日历记录每一次工作  ·  每天 24 小时，每月 30 天", 13, host.MUTED)
	host.spring(foot)
	host.label(foot, "故事生成器  /  每次游玩都会留下不同历史", 13, host.DIM)
	host.sound.event("enter")

func next_page() -> void:
	if page_index + 1 >= PAGES.size():
		finish()
		return
	page_index += 1
	render()

func back() -> bool:
	if page_index <= 0:
		return false
	page_index -= 1
	render()
	return true

func finish() -> void:
	var callback := on_finished
	on_finished = Callable()
	if callback.is_valid():
		callback.call()

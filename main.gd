extends Control

const Puzzle = preload("res://puzzle.gd")
const SfxScript = preload("res://sfx.gd")
const SaveDataScript = preload("res://save_data.gd")

const WORDS := [
	"",
	"one", "two", "three", "four", "five",
	"six", "seven", "eight", "nine", "ten",
	"eleven", "twelve", "thirteen", "fourteen", "fifteen",
	"sixteen", "seventeen", "eighteen", "nineteen", "twenty",
	"twenty-one", "twenty-two", "twenty-three", "twenty-four",
]
const ROW_COLORS := [
	Color("b9e3ec"),
	Color("f5c5b4"),
	Color("f5e185"),
	Color("cdc2ea"),
	Color("bde4cb"),
]
const DIFF_KEYS := ["easy", "normal", "hard"]
const DIFF_NAMES := ["简单", "普通", "困难"]
const DIFF_STEPS_BY_N := {
	3: [10, 24, 45],
	4: [16, 40, 85],
	5: [16, 40, 100],
}
const SPEED_LABELS := ["慢速", "中速", "快速"]
const SPEED_SECONDS := [0.36, 0.18, 0.08]
const HINT_PATH := "user://slide_hint_seen"
const RELEASES_API := "https://api.github.com/repos/JeffGu98/huarongdao/releases/latest"
const RELEASES_PAGE := "https://github.com/JeffGu98/huarongdao/releases/latest"
const SEEN_PATH := "user://update_seen.cfg"
const SWIPE_THRESHOLD := 24.0

var sfx: Node
var save_data: RefCounted

var grid_size := 5
var diff_key := "easy"
var deal_steps := 16
var is_daily := false
var daily_date := ""

var board: Array = []
var tiles := {}
var slots: Array = []
var home_dots := {}
var number_labels := {}
var word_labels := {}
var undo_stack: Array = []
var history: Array = []
var move_count := 0
var elapsed_sec := 0.0
var timer_running := false
var used_auto_solve := false

var busy := false
var play_token := 0
var source_text := "照片局面"
var note_text := ""
var mode := "play"
var speed_index := 0
var playback := false
var assisted := false
var hint_value := 0
var reject_value := 0
var show_hint := true
var note_is_warn := false
var stop_after := -1

var saved_play_state := {}
var _style_cache := {}
var _cached_radius := -1

# Swipe / touch tracking + rapid-tap queue
var _drag_tile := 0
var _drag_start := Vector2.ZERO
var _drag_triggered := false
var _down_consumed_tile := 0
var _queued_tile := 0
var _queued_dir := Vector2i.ZERO

# Layout & UI nodes
var font_regular: Font
var font_bold: Font
var tile_px := 140.0
var gap_px := 10.0
var frame_px := 12.0
var laying_out := false

var _page_margin: MarginContainer
var _root_column: VBoxContainer
var _sound_button: Button
var _verify_toggle_button: Button
var _play_header_box: VBoxContainer
var _size_buttons := {}
var _diff_buttons := {}
var _daily_button: Button

var subtitle_label: Label
var board_host: Control
var board_root: Panel
var banner: Panel
var verdict_label: Label
var timer_label: Label
var best_label: Label
var _hud_hbox: HBoxContainer
var stats_label: Label
var note_label: Label

var _play_bar: HBoxContainer
var _playback_bar: HBoxContainer
var _verify_grid: GridContainer
var action_buttons: Array = []
var speed_button: Button
var stop_button: Button
var _verify_speed_button: Button
var _verify_stop_button: Button
var _undo_button: Button
var _new_deal_button: Button

var _victory_overlay: Control
var _confetti_layer: Control
var _release_url := RELEASES_PAGE
var _update_bar: Control


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	font_regular = _make_font(400)
	font_bold = _make_font(700)
	var theme := Theme.new()
	theme.default_font = font_regular
	theme.default_font_size = 26
	self.theme = theme

	save_data = SaveDataScript.new()
	save_data.load_data()

	sfx = SfxScript.new()
	sfx.sound_enabled = save_data.is_sound_enabled()
	sfx.haptics_enabled = save_data.is_haptics_enabled()
	add_child(sfx)

	show_hint = not FileAccess.file_exists(HINT_PATH)

	_build_ui()
	_apply_safe_area()

	# Try resuming saved play-mode session; otherwise start fresh 5x5 easy board
	var resumed: Dictionary = save_data.load_resume()
	if not resumed.is_empty() and _try_restore_resume(resumed):
		pass
	else:
		grid_size = save_data.get_last_grid_size()
		_start_deal_by_key("easy")

	resized.connect(_on_viewport_resized)
	get_viewport().size_changed.connect(_on_viewport_resized)
	_check_for_update()


func _process(delta: float) -> void:
	if timer_running and mode == "play" and not playback and not Puzzle.is_solved(board):
		elapsed_sec += delta
		if timer_label != null:
			timer_label.text = _format_time(elapsed_sec)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_persist_current_play()


func _on_viewport_resized() -> void:
	_apply_safe_area()
	_layout_board()


func _apply_safe_area() -> void:
	if _page_margin == null:
		return
	var top_pad := 12
	var bottom_pad := 12
	if OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios"):
		var safe := DisplayServer.get_display_safe_area()
		var win := DisplayServer.window_get_size()
		var vp := get_viewport_rect().size
		if win.y > 0 and vp.y > 0.0 and safe.position.y > 0:
			top_pad = maxi(12, int(round(float(safe.position.y) * (vp.y / float(win.y)))) + 6)
		var bottom_inset := win.y - (safe.position.y + safe.size.y)
		if win.y > 0 and vp.y > 0.0 and bottom_inset > 0:
			bottom_pad = maxi(12, int(round(float(bottom_inset) * (vp.y / float(win.y)))) + 6)
	if _update_bar != null and is_instance_valid(_update_bar):
		bottom_pad = maxi(bottom_pad, 96)
	_page_margin.add_theme_constant_override("margin_left", 14)
	_page_margin.add_theme_constant_override("margin_right", 14)
	_page_margin.add_theme_constant_override("margin_top", top_pad)
	_page_margin.add_theme_constant_override("margin_bottom", bottom_pad)


func _build_ui() -> void:
	var background := ColorRect.new()
	background.color = Color("f4f0e7")
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page_margin = margin
	add_child(margin)

	var column := VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override("separation", 10)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_column = column
	margin.add_child(column)

	# --- Header Row ---
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(header)

	var title_box := HBoxContainer.new()
	title_box.add_theme_constant_override("separation", 8)
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_box)

	var title := Label.new()
	title.text = "数字华容道"
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", font_bold)
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color("1d1a17"))
	title_box.add_child(title)

	var version := str(ProjectSettings.get_setting("application/config/version", "")).strip_edges()
	if not version.is_empty():
		var version_label := Label.new()
		version_label.name = "VersionLabel"
		version_label.text = version if version.begins_with("v") or version.begins_with("V") else "v%s" % version
		version_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		version_label.add_theme_font_size_override("font_size", 16)
		version_label.add_theme_color_override("font_color", Color("8a8175"))
		title_box.add_child(version_label)

	_sound_button = _pill_button("音效 开", Color("e9e2d4"), Color("2b2621"), _on_toggle_sound)
	_sound_button.custom_minimum_size = Vector2(96, 42)
	header.add_child(_sound_button)

	_verify_toggle_button = _pill_button("照片验证", Color("e9e2d4"), Color("2b2621"), _on_toggle_verify)
	_verify_toggle_button.custom_minimum_size = Vector2(114, 42)
	header.add_child(_verify_toggle_button)

	# --- Play Mode Selectors (Size + Difficulty/Daily) ---
	_play_header_box = VBoxContainer.new()
	_play_header_box.add_theme_constant_override("separation", 6)
	_play_header_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(_play_header_box)

	var size_row := HBoxContainer.new()
	size_row.add_theme_constant_override("separation", 6)
	size_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_header_box.add_child(size_row)
	for n in Puzzle.SUPPORTED_SIZES:
		var btn := _pill_button("%d×%d" % [n, n], Color("ebe4d7"), Color("3c362f"), _on_select_size.bind(n))
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 42)
		size_row.add_child(btn)
		_size_buttons[n] = btn
		action_buttons.append(btn)

	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 6)
	diff_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_header_box.add_child(diff_row)
	for i in range(DIFF_KEYS.size()):
		var k: String = DIFF_KEYS[i]
		var btn := _pill_button(DIFF_NAMES[i], Color("ebe4d7"), Color("3c362f"), _start_deal_by_key.bind(k))
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 42)
		diff_row.add_child(btn)
		_diff_buttons[k] = btn
		action_buttons.append(btn)
	_daily_button = _pill_button("每日一局", Color("f4dfba"), Color("6c4410"), _start_daily)
	_daily_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_daily_button.custom_minimum_size = Vector2(0, 42)
	diff_row.add_child(_daily_button)
	action_buttons.append(_daily_button)

	# --- Verify Mode Subtitle ---
	subtitle_label = Label.new()
	subtitle_label.text = "核对照片局面（5×5）：这一局 23/24 互换，无法靠滑动还原。"
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle_label.add_theme_font_size_override("font_size", 19)
	subtitle_label.add_theme_color_override("font_color", Color("665e53"))
	subtitle_label.visible = false
	column.add_child(subtitle_label)

	# --- Status HUD Strip ---
	banner = Panel.new()
	banner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	banner.custom_minimum_size = Vector2(0, 58)
	column.add_child(banner)

	var hud_margin := MarginContainer.new()
	hud_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud_margin.add_theme_constant_override("margin_left", 16)
	hud_margin.add_theme_constant_override("margin_right", 16)
	banner.add_child(hud_margin)

	_hud_hbox = HBoxContainer.new()
	_hud_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hud_hbox.add_theme_constant_override("separation", 10)
	hud_margin.add_child(_hud_hbox)

	verdict_label = Label.new()
	verdict_label.name = "Verdict"
	verdict_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	verdict_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	verdict_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	verdict_label.add_theme_font_override("font", font_bold)
	verdict_label.add_theme_font_size_override("font_size", 26)
	_hud_hbox.add_child(verdict_label)

	timer_label = Label.new()
	timer_label.name = "TimerLabel"
	timer_label.text = "00:00"
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	timer_label.add_theme_font_override("font", font_bold)
	timer_label.add_theme_font_size_override("font_size", 24)
	timer_label.add_theme_color_override("font_color", Color("4a433b"))
	_hud_hbox.add_child(timer_label)

	best_label = Label.new()
	best_label.name = "BestLabel"
	best_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	best_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	best_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	best_label.add_theme_font_size_override("font_size", 18)
	best_label.add_theme_color_override("font_color", Color("6f665a"))
	_hud_hbox.add_child(best_label)

	# --- Board Host (takes maximum vertical space) ---
	board_host = Control.new()
	board_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board_host.resized.connect(_layout_board)
	column.add_child(board_host)

	board_root = Panel.new()
	board_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tray := StyleBoxFlat.new()
	tray.bg_color = Color("fbf8f2")
	tray.set_corner_radius_all(24)
	tray.border_color = Color("e5dccb")
	tray.set_border_width_all(2)
	tray.shadow_color = Color(0.18, 0.14, 0.1, 0.10)
	tray.shadow_size = 12
	tray.shadow_offset = Vector2(0, 5)
	board_root.add_theme_stylebox_override("panel", tray)
	board_host.add_child(board_root)

	# --- Stats (Verify mode) & Note ---
	stats_label = _body_label()
	stats_label.visible = false
	column.add_child(stats_label)

	note_label = _body_label()
	note_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note_label.add_theme_font_size_override("font_size", 20)
	note_label.add_theme_color_override("font_color", Color("524a41"))
	column.add_child(note_label)

	# --- Play Mode Action Bar (clean single row) ---
	_play_bar = HBoxContainer.new()
	_play_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_bar.add_theme_constant_override("separation", 8)
	column.add_child(_play_bar)

	_new_deal_button = _action_button("新开局", Color("9fd4ef"), _on_new_deal)
	_play_bar.add_child(_new_deal_button)
	_undo_button = _action_button("撤销", Color("e4def4"), _on_undo)
	_play_bar.add_child(_undo_button)
	_play_bar.add_child(_action_button("提示", Color("f6e27a"), _on_hint))
	_play_bar.add_child(_action_button("自动还原", Color("b7e3c8"), _on_solve))

	# --- Playback Controls Bar (shown cleanly during auto-solve) ---
	_playback_bar = HBoxContainer.new()
	_playback_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_playback_bar.add_theme_constant_override("separation", 8)
	_playback_bar.visible = false
	column.add_child(_playback_bar)

	speed_button = _action_button("速度：慢速", Color("d7ebe3"), _on_speed)
	_playback_bar.add_child(speed_button)
	stop_button = _action_button("停止演示", Color("f3c1b0"), _on_stop)
	stop_button.disabled = true
	_playback_bar.add_child(stop_button)

	# --- Verify Mode Grid ---
	_verify_grid = GridContainer.new()
	_verify_grid.columns = 3
	_verify_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_verify_grid.add_theme_constant_override("h_separation", 8)
	_verify_grid.add_theme_constant_override("v_separation", 8)
	_verify_grid.visible = false
	column.add_child(_verify_grid)

	_grid_button(_verify_grid, "重置照片", Color("efe6d6"), _on_reset)
	_grid_button(_verify_grid, "交换 23/24", Color("f3c1b0"), _on_swap)
	_grid_button(_verify_grid, "8 步浅局", Color("f6e27a"), _on_scramble)
	_grid_button(_verify_grid, "自动还原", Color("b7e3c8"), _on_solve)
	_verify_speed_button = _action_button("慢速", Color("d7ebe3"), _on_speed)
	_verify_grid.add_child(_verify_speed_button)
	_verify_stop_button = _action_button("停止", Color("f3c1b0"), _on_stop)
	_verify_stop_button.disabled = true
	_verify_grid.add_child(_verify_stop_button)
	_grid_button(_verify_grid, "返回对局", Color("9fd4ef"), _leave_verify)

	# --- Confetti Layer ---
	_confetti_layer = Control.new()
	_confetti_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_confetti_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_confetti_layer)


func _rebuild_board_nodes(n: int) -> void:
	for child in board_root.get_children():
		child.queue_free()
	slots.clear()
	tiles.clear()
	home_dots.clear()
	number_labels.clear()
	word_labels.clear()
	_style_cache.clear()
	_cached_radius = -1

	for _index in range(n * n):
		var slot := Panel.new()
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		board_root.add_child(slot)
		slots.append(slot)

	for value in range(1, n * n):
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.pivot_offset = Vector2(tile_px * 0.5, tile_px * 0.5)

		var number := Label.new()
		number.name = "Number"
		number.mouse_filter = Control.MOUSE_FILTER_IGNORE
		number.text = str(value)
		number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		number.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		number.add_theme_font_override("font", font_bold)
		number.add_theme_color_override("font_color", Color("1e1b18"))
		button.add_child(number)

		var word := Label.new()
		word.mouse_filter = Control.MOUSE_FILTER_IGNORE
		word.text = WORDS[value] if value < WORDS.size() else ""
		word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		word.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		word.add_theme_color_override("font_color", Color("2d3840"))
		word.visible = false
		button.add_child(word)

		var dot := Panel.new()
		dot.name = "HomeDot"
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var dot_style := StyleBoxFlat.new()
		dot_style.bg_color = Color("1f8a52")
		dot_style.set_corner_radius_all(99)
		dot.add_theme_stylebox_override("panel", dot_style)
		dot.visible = false
		button.add_child(dot)

		button.button_down.connect(_on_tile_down.bind(value))
		button.button_up.connect(_on_tile_up.bind(value))
		button.gui_input.connect(_on_tile_gui_input.bind(value))

		board_root.add_child(button)
		tiles[value] = button
		number_labels[value] = number
		word_labels[value] = word
		home_dots[value] = dot

	_layout_board()


func _make_font(weight: int) -> Font:
	if FileAccess.file_exists("res://fonts/NotoSansSC.ttf"):
		var bundled := load("res://fonts/NotoSansSC.ttf") as Font
		if bundled != null:
			var variation := FontVariation.new()
			variation.base_font = bundled
			variation.variation_opentype = {"wght": weight}
			return variation
	var fallback := SystemFont.new()
	fallback.font_names = PackedStringArray([
		"PingFang SC", "Noto Sans CJK SC", "Noto Sans SC", "Heiti SC", "Droid Sans Fallback",
	])
	fallback.font_weight = weight
	return fallback


func _layout_board() -> void:
	if laying_out or board_host == null or board_root == null:
		return
	var avail := board_host.size
	if avail.x < 80.0 or avail.y < 80.0:
		return
	laying_out = true
	var n := grid_size if mode == "play" else Puzzle.N
	var side := minf(avail.x, avail.y)
	frame_px = clampf(side * 0.016, 6.0, 14.0)
	gap_px = clampf(side * (0.018 if n <= 4 else 0.012), 5.0, 12.0)
	tile_px = (side - frame_px * 2.0 - gap_px * float(n - 1)) / float(n)
	board_root.custom_minimum_size = Vector2.ZERO
	board_root.size = Vector2(side, side)
	board_root.position = Vector2((avail.x - side) * 0.5, (avail.y - side) * 0.5)
	var radius := maxi(int(tile_px * 0.16), 8)
	if radius != _cached_radius:
		_style_cache.clear()
		_cached_radius = radius
	var number_size := int(tile_px * (0.58 if n <= 3 else (0.62 if n == 4 else 0.66)))
	var word_size := mini(int(tile_px * 0.16), int((tile_px - 8.0) / 6.6))
	word_size = maxi(word_size, 12)
	var dot_sz := clampf(tile_px * 0.095, 7.0, 12.0)

	for index in range(slots.size()):
		var slot: Panel = slots[index]
		slot.position = _cell_origin(index, n)
		slot.size = Vector2(tile_px, tile_px)
		slot.custom_minimum_size = Vector2.ZERO

	for value in tiles.keys():
		var button: Button = tiles[value]
		button.custom_minimum_size = Vector2.ZERO
		button.size = Vector2(tile_px, tile_px)
		button.pivot_offset = Vector2(tile_px * 0.5, tile_px * 0.5)
		var number: Label = number_labels[value]
		number.position = Vector2(0, tile_px * 0.06)
		number.size = Vector2(tile_px, tile_px * 0.86)
		number.add_theme_font_size_override("font_size", number_size)
		var word: Label = word_labels[value]
		word.position = Vector2(2, tile_px * 0.64)
		word.size = Vector2(tile_px - 4, tile_px * 0.30)
		word.clip_text = true
		word.add_theme_font_size_override("font_size", word_size)
		var dot: Panel = home_dots[value]
		dot.size = Vector2(dot_sz, dot_sz)
		dot.position = Vector2(tile_px - dot_sz - tile_px * 0.09, tile_px * 0.09)

	var tray := board_root.get_theme_stylebox("panel") as StyleBoxFlat
	if tray != null:
		tray.set_corner_radius_all(maxi(radius + 6, 16))
	if not board.is_empty():
		_place_tiles()
	laying_out = false


func _pill_button(text: String, bg: Color, fg: Color, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 19)
	button.add_theme_font_override("font", font_bold)
	_apply_pill_style(button, bg, fg, false)
	button.pressed.connect(callback)
	return button


func _apply_pill_style(button: Button, bg: Color, fg: Color, active: bool) -> void:
	var fill := Color("2b2621") if active else bg
	var text_col := Color("fbf8f2") if active else fg
	button.add_theme_color_override("font_color", text_col)
	button.add_theme_color_override("font_hover_color", text_col)
	button.add_theme_color_override("font_pressed_color", text_col)
	button.add_theme_color_override("font_disabled_color", Color(text_col.r, text_col.g, text_col.b, 0.45))
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var style := StyleBoxFlat.new()
		style.set_corner_radius_all(12)
		style.content_margin_left = 10
		style.content_margin_right = 10
		style.content_margin_top = 6
		style.content_margin_bottom = 6
		style.bg_color = fill
		if state == "hover":
			style.bg_color = fill.lightened(0.06)
		elif state == "pressed":
			style.bg_color = fill.darkened(0.08)
		elif state == "disabled":
			style.bg_color = fill.darkened(0.10)
		button.add_theme_stylebox_override(state, style)


func _action_button(text: String, color: Color, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size = Vector2(0, 62)
	button.add_theme_font_override("font", font_bold)
	button.add_theme_font_size_override("font_size", 22)
	button.add_theme_color_override("font_color", Color("1c140f"))
	button.add_theme_color_override("font_hover_color", Color("1c140f"))
	button.add_theme_color_override("font_pressed_color", Color("1c140f"))
	button.add_theme_color_override("font_disabled_color", Color(0.11, 0.08, 0.06, 0.40))
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var style := StyleBoxFlat.new()
		style.set_corner_radius_all(14)
		style.content_margin_left = 10
		style.content_margin_right = 10
		style.content_margin_top = 10
		style.content_margin_bottom = 10
		style.bg_color = color
		if state == "hover":
			style.bg_color = color.lightened(0.06)
		elif state == "pressed":
			style.bg_color = color.darkened(0.08)
		elif state == "disabled":
			style.bg_color = color.darkened(0.12)
		button.add_theme_stylebox_override(state, style)
	button.pressed.connect(callback)
	action_buttons.append(button)
	return button


func _grid_button(grid: GridContainer, text: String, color: Color, callback: Callable) -> Button:
	var button := _action_button(text, color, callback)
	grid.add_child(button)
	return button


func _body_label() -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_color", Color("2c2824"))
	return label


func _cell_origin(index: int, n: int = -1) -> Vector2:
	var dim := n if n > 0 else (grid_size if mode == "play" else Puzzle.N)
	var row := int(index / dim)
	var col := index % dim
	return Vector2(frame_px + col * (tile_px + gap_px), frame_px + row * (tile_px + gap_px))


func _format_time(sec: float) -> String:
	var total := maxi(0, int(floor(sec)))
	var mins := int(total / 60)
	var rem := total % 60
	return "%02d:%02d" % [mins, rem]


func _current_record_key() -> String:
	return "daily" if is_daily else diff_key


func _on_toggle_sound() -> void:
	sfx.sound_enabled = not sfx.sound_enabled
	sfx.haptics_enabled = sfx.sound_enabled
	save_data.set_sound_enabled(sfx.sound_enabled)
	save_data.set_haptics_enabled(sfx.haptics_enabled)
	if sfx.sound_enabled:
		sfx.play_slide(1)
	_apply_mode()


func _on_toggle_verify() -> void:
	if busy:
		return
	if mode == "verify":
		_leave_verify()
	else:
		_enter_verify()


func _on_select_size(n: int) -> void:
	if busy or n == grid_size:
		return
	grid_size = n
	save_data.set_last_grid_size(n)
	if is_daily:
		_start_daily()
	else:
		_start_deal_by_key(diff_key)


func _on_new_deal() -> void:
	if busy:
		return
	_dismiss_victory()
	if is_daily:
		_start_daily()
	else:
		_start_deal_by_key(diff_key)


func _start_deal_by_key(key: String) -> void:
	if busy:
		return
	var idx := DIFF_KEYS.find(key)
	if idx < 0:
		idx = 0
	diff_key = DIFF_KEYS[idx]
	is_daily = false
	daily_date = ""
	var steps_list: Array = DIFF_STEPS_BY_N.get(grid_size, [16, 40, 100])
	_start_deal(int(steps_list[idx]))


func _start_deal(steps: int) -> void:
	if busy:
		return
	_dismiss_victory()
	play_token += 1
	playback = false
	assisted = false
	used_auto_solve = false
	mode = "play"
	is_daily = false
	daily_date = ""
	deal_steps = steps
	var steps_list: Array = DIFF_STEPS_BY_N.get(grid_size, [16, 40, 100])
	var found_idx := steps_list.find(steps)
	if found_idx >= 0:
		diff_key = DIFF_KEYS[found_idx]
	if slots.size() != grid_size * grid_size:
		_rebuild_board_nodes(grid_size)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	board = Puzzle.shuffled_board(steps, rng, grid_size)
	move_count = 0
	elapsed_sec = 0.0
	timer_running = false
	undo_stack.clear()
	history.clear()
	saved_play_state.clear()
	hint_value = 0
	reject_value = 0
	_queued_tile = 0
	_queued_dir = Vector2i.ZERO
	source_text = "%d×%d %s开局" % [grid_size, grid_size, DIFF_NAMES[DIFF_KEYS.find(diff_key)]]
	note_is_warn = false
	note_text = _idle_note()
	_place_tiles()
	_refresh()
	_persist_current_play()


func _start_daily() -> void:
	if busy:
		return
	_dismiss_victory()
	play_token += 1
	playback = false
	assisted = false
	used_auto_solve = false
	mode = "play"
	is_daily = true
	daily_date = Time.get_date_string_from_system()
	if slots.size() != grid_size * grid_size:
		_rebuild_board_nodes(grid_size)
	board = Puzzle.daily_board(grid_size, daily_date)
	move_count = 0
	elapsed_sec = 0.0
	timer_running = false
	undo_stack.clear()
	history.clear()
	saved_play_state.clear()
	hint_value = 0
	reject_value = 0
	_queued_tile = 0
	_queued_dir = Vector2i.ZERO
	source_text = "每日一局 %s" % daily_date
	note_is_warn = false
	note_text = "每日固定局面（%s），祝你破纪录！" % daily_date
	_place_tiles()
	_refresh()
	_persist_current_play()


func _try_restore_resume(resumed: Dictionary) -> bool:
	var n := int(resumed.get("grid_size", 5))
	var saved_b: Array = resumed.get("board", [])
	if not (n in Puzzle.SUPPORTED_SIZES) or saved_b.size() != n * n:
		return false
	if not Puzzle.solvable(saved_b) or Puzzle.is_solved(saved_b):
		return false
	grid_size = n
	diff_key = str(resumed.get("diff_key", "easy"))
	if not (diff_key in DIFF_KEYS):
		diff_key = "easy"
	deal_steps = int(resumed.get("deal_steps", 16))
	is_daily = bool(resumed.get("is_daily", false))
	daily_date = str(resumed.get("daily_date", ""))
	if is_daily and daily_date != Time.get_date_string_from_system():
		return false
	mode = "play"
	_rebuild_board_nodes(grid_size)
	board = saved_b.duplicate()
	move_count = int(resumed.get("move_count", 0))
	elapsed_sec = float(resumed.get("elapsed_sec", 0.0))
	timer_running = move_count > 0
	undo_stack = resumed.get("undo_stack", []).duplicate(true)
	history.clear()
	hint_value = 0
	reject_value = 0
	source_text = "恢复上次对局"
	note_is_warn = false
	note_text = "已恢复上次未完成的 %d×%d 对局。" % [grid_size, grid_size]
	_place_tiles()
	_refresh()
	return true


func _persist_current_play() -> void:
	if save_data == null or mode != "play" or board.is_empty():
		return
	if Puzzle.is_solved(board) or used_auto_solve:
		save_data.clear_resume()
		return
	var trimmed_undo: Array = undo_stack
	if trimmed_undo.size() > 60:
		trimmed_undo = trimmed_undo.slice(trimmed_undo.size() - 60)
	save_data.save_resume({
		"grid_size": grid_size,
		"diff_key": diff_key,
		"deal_steps": deal_steps,
		"is_daily": is_daily,
		"daily_date": daily_date,
		"board": board.duplicate(),
		"move_count": move_count,
		"elapsed_sec": elapsed_sec,
		"undo_stack": trimmed_undo,
	})


func _load_photo() -> void:
	_dismiss_victory()
	play_token += 1
	playback = false
	assisted = false
	busy = false
	if slots.size() != Puzzle.N * Puzzle.N:
		_rebuild_board_nodes(Puzzle.N)
	board = Puzzle.photo_board()
	move_count = 0
	undo_stack.clear()
	history.clear()
	hint_value = 0
	reject_value = 0
	source_text = "照片局面"
	note_is_warn = false
	note_text = "照片里只有 23 和 24 互换。数字逆序数是奇数，滑动改不了这个奇偶。"
	_place_tiles()
	_refresh()


func _enter_verify() -> void:
	if busy:
		return
	_dismiss_victory()
	if mode != "verify":
		saved_play_state = {
			"grid_size": grid_size,
			"diff_key": diff_key,
			"deal_steps": deal_steps,
			"is_daily": is_daily,
			"daily_date": daily_date,
			"board": board.duplicate(),
			"undo_stack": undo_stack.duplicate(true),
			"move_count": move_count,
			"elapsed_sec": elapsed_sec,
			"timer_running": timer_running,
		}
	timer_running = false
	mode = "verify"
	_load_photo()


func _leave_verify() -> void:
	if busy:
		return
	mode = "play"
	hint_value = 0
	reject_value = 0
	note_is_warn = false
	if saved_play_state.is_empty():
		_start_deal_by_key(diff_key)
		return
	grid_size = int(saved_play_state["grid_size"])
	diff_key = str(saved_play_state["diff_key"])
	deal_steps = int(saved_play_state["deal_steps"])
	is_daily = bool(saved_play_state["is_daily"])
	daily_date = str(saved_play_state["daily_date"])
	if slots.size() != grid_size * grid_size:
		_rebuild_board_nodes(grid_size)
	board = saved_play_state["board"].duplicate()
	undo_stack = saved_play_state["undo_stack"].duplicate(true)
	move_count = int(saved_play_state["move_count"])
	elapsed_sec = float(saved_play_state["elapsed_sec"])
	timer_running = bool(saved_play_state["timer_running"]) and not Puzzle.is_solved(board)
	note_text = _idle_note()
	_place_tiles()
	_refresh()


func _step_duration() -> float:
	return float(SPEED_SECONDS[speed_index])


func _idle_note() -> String:
	if mode == "verify":
		return "照片里只有 23 和 24 互换。数字逆序数是奇数，滑动改不了这个奇偶。"
	if Puzzle.is_solved(board):
		return "还原完成！点新开局再来一局，或切换阶数挑战。"
	if show_hint:
		return "滑动或点击同行/同列数字即可整排推进；长按可查看英文。"
	return ""


func _mark_hint_seen() -> void:
	show_hint = false
	var file := FileAccess.open(HINT_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string("1")
		file.close()


func _set_word_visible(value: int, shown: bool) -> void:
	if word_labels.has(value):
		var word: Label = word_labels[value]
		word.visible = shown


func _apply_mode() -> void:
	var verifying := mode == "verify"
	_play_header_box.visible = not verifying
	subtitle_label.visible = verifying
	stats_label.visible = verifying
	timer_label.visible = not verifying
	best_label.visible = not verifying
	verdict_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if verifying else HORIZONTAL_ALIGNMENT_LEFT

	_play_bar.visible = (not verifying) and (not playback or not assisted)
	_playback_bar.visible = (not verifying) and playback and assisted
	_verify_grid.visible = verifying

	_sound_button.text = "音效 开" if sfx.sound_enabled else "音效 关"
	_verify_toggle_button.text = "返回对局" if verifying else "照片验证"
	_apply_pill_style(_verify_toggle_button, Color("e9e2d4"), Color("2b2621"), verifying)

	if speed_button != null:
		speed_button.text = "速度：%s" % str(SPEED_LABELS[speed_index])
	if _verify_speed_button != null:
		_verify_speed_button.text = str(SPEED_LABELS[speed_index])
	if stop_button != null:
		stop_button.disabled = not playback
	if _verify_stop_button != null:
		_verify_stop_button.disabled = not playback
	if _undo_button != null:
		_undo_button.disabled = busy or undo_stack.is_empty()

	if verifying:
		return

	for n in Puzzle.SUPPORTED_SIZES:
		var btn: Button = _size_buttons[n]
		_apply_pill_style(btn, Color("ebe4d7"), Color("3c362f"), n == grid_size)

	for i in range(DIFF_KEYS.size()):
		var k: String = DIFF_KEYS[i]
		var btn: Button = _diff_buttons[k]
		_apply_pill_style(btn, Color("ebe4d7"), Color("3c362f"), (not is_daily) and diff_key == k)

	var today := Time.get_date_string_from_system()
	var daily_done: bool = save_data.is_daily_completed(grid_size, today)
	_daily_button.text = "每日 ✓" if daily_done else "每日一局"
	_apply_pill_style(_daily_button, Color("e2f2e8") if daily_done else Color("f4dfba"), Color("1b6e42") if daily_done else Color("6c4410"), is_daily)

	if _new_deal_button != null:
		_new_deal_button.text = "再来一局" if (not board.is_empty() and Puzzle.is_solved(board)) else "新开局"


func _on_speed() -> void:
	speed_index = (speed_index + 1) % SPEED_LABELS.size()
	_apply_mode()


func _on_stop() -> void:
	if not playback:
		return
	play_token += 1
	playback = false
	assisted = false
	busy = false
	hint_value = 0
	note_is_warn = false
	note_text = "已停下。"
	_set_buttons_disabled(false)
	_restyle()
	_refresh()


func _place_tiles() -> void:
	var n := grid_size if mode == "play" else Puzzle.N
	for index in range(board.size()):
		var value := int(board[index])
		if value == 0 or not tiles.has(value):
			continue
		var button: Button = tiles[value]
		button.position = _cell_origin(index, n)
		button.size = Vector2(tile_px, tile_px)
		button.scale = Vector2.ONE
	_restyle()


func _get_cached_slot_style(is_blank: bool) -> StyleBoxFlat:
	var key := "slot_blank" if is_blank else "slot_norm"
	if _style_cache.has(key):
		return _style_cache[key]
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(maxi(int(tile_px * 0.16), 10))
	style.bg_color = Color("d8d1c4") if is_blank else Color("ede7dc")
	_style_cache[key] = style
	return style


func _get_cached_tile_style(row_idx: int, state_tag: String) -> StyleBoxFlat:
	var key := "tile_%d_%s" % [row_idx, state_tag]
	if _style_cache.has(key):
		return _style_cache[key]
	var base: Color = ROW_COLORS[row_idx % ROW_COLORS.size()]
	var style := StyleBoxFlat.new()
	style.bg_color = base.lightened(0.08) if state_tag == "home" else base
	style.set_corner_radius_all(maxi(int(tile_px * 0.16), 10))
	style.shadow_color = Color(0.18, 0.13, 0.08, 0.14)
	style.shadow_size = 4
	style.shadow_offset = Vector2(0, 3)
	if state_tag == "hint":
		style.border_color = Color("1d4e89")
		style.set_border_width_all(maxi(int(tile_px * 0.08), 6))
	elif state_tag == "reject":
		style.border_color = Color("c2410c")
		style.set_border_width_all(maxi(int(tile_px * 0.08), 6))
	elif state_tag == "verify_misplaced":
		style.border_color = Color("9d1c22")
		style.set_border_width_all(maxi(int(tile_px * 0.045), 4))
	elif state_tag == "home":
		style.border_color = Color("2f855a")
		style.set_border_width_all(maxi(int(tile_px * 0.025), 2))
	else:
		style.border_color = base.darkened(0.14)
		style.border_width_bottom = maxi(int(tile_px * 0.03), 3)
	_style_cache[key] = style
	return style


func _restyle() -> void:
	var n := grid_size if mode == "play" else Puzzle.N
	var blank := int(board.find(0))
	var blank_style := _get_cached_slot_style(true)
	var norm_slot_style := _get_cached_slot_style(false)
	for index in range(slots.size()):
		var slot: Panel = slots[index]
		slot.add_theme_stylebox_override("panel", blank_style if index == blank else norm_slot_style)

	for value in tiles.keys():
		var home := int(value) - 1
		var here := int(board.find(value))
		var row_idx := int((int(value) - 1) / n)
		var state_tag := "normal"
		if value == hint_value:
			state_tag = "hint"
		elif value == reject_value:
			state_tag = "reject"
		elif mode == "verify" and here != home:
			state_tag = "verify_misplaced"
		elif mode == "play" and here == home:
			state_tag = "home"

		var style := _get_cached_tile_style(row_idx, state_tag)
		var button: Button = tiles[value]
		button.add_theme_stylebox_override("normal", style)
		button.add_theme_stylebox_override("hover", style)
		button.add_theme_stylebox_override("pressed", style)
		button.add_theme_stylebox_override("focus", style)

		if home_dots.has(value):
			var dot: Panel = home_dots[value]
			dot.visible = (mode == "play" and here == home and value != hint_value and value != reject_value)


func _refresh() -> void:
	var numbered := Puzzle.numbered_inversions(board)
	var blank_inversions := Puzzle.inversions(board)
	var blank_distance := Puzzle.manhattan_blank(board)
	var distance := Puzzle.tile_manhattan(board)
	var solved := Puzzle.is_solved(board)
	var can_solve := Puzzle.solvable(board)
	var verdict := "已还原" if solved else ("可解" if can_solve else "不可解")
	var color := Color("1b7f4a") if solved else (Color("8a5a12") if can_solve else Color("a3262c"))

	if mode == "play" and not solved:
		verdict_label.text = "步数 %d" % move_count
		color = Color("1d1a17")
	else:
		verdict_label.text = "%s    步数 %d" % [verdict, move_count]
	verdict_label.add_theme_color_override("font_color", color)

	timer_label.text = _format_time(elapsed_sec)
	if mode == "play":
		var rec: Dictionary = save_data.get_record(grid_size, _current_record_key())
		if int(rec["best_moves"]) > 0:
			best_label.text = "最佳 %d步·%s" % [int(rec["best_moves"]), _format_time(float(rec["best_time"]))]
		else:
			best_label.text = "最佳 --"

	var band := StyleBoxFlat.new()
	band.set_corner_radius_all(16)
	band.bg_color = Color("e3f5e9") if solved else (Color("ebe5d8") if mode == "play" else (Color("f8efd4") if can_solve else Color("f8e4e1")))
	banner.add_theme_stylebox_override("panel", band)

	stats_label.text = "来源：%s\n数字逆序数（不计空格）%d，奇偶为%s。含空格逆序数 %d，空格曼哈顿 %d。棋子曼哈顿 %d。" % [
		source_text,
		numbered,
		"奇" if numbered % 2 else "偶",
		blank_inversions,
		blank_distance,
		distance,
	]
	note_label.text = note_text
	note_label.visible = note_text != ""
	note_label.add_theme_color_override("font_color", Color("a3262c") if note_is_warn else Color("524a41"))
	_apply_mode()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	var dr := 0
	var dc := 0
	match key.keycode:
		KEY_LEFT, KEY_A:
			dc = -1
		KEY_RIGHT, KEY_D:
			dc = 1
		KEY_UP, KEY_W:
			dr = -1
		KEY_DOWN, KEY_S:
			dr = 1
		_:
			return
	accept_event()
	if busy:
		if not playback:
			_queued_dir = Vector2i(dc, dr)
			_queued_tile = 0
		return
	_play_steps([{"dr": dr, "dc": dc}])


func _on_tile_gui_input(event: InputEvent, value: int) -> void:
	if playback and assisted:
		return
	if _down_consumed_tile == value:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_drag_tile = value
				_drag_start = mb.position
				_drag_triggered = false
			else:
				_drag_tile = 0
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_drag_tile = value
			_drag_start = st.position
			_drag_triggered = false
		else:
			_drag_tile = 0
	elif (event is InputEventMouseMotion or event is InputEventScreenDrag) and _drag_tile == value and not _drag_triggered:
		var pos: Vector2 = event.position
		var delta := pos - _drag_start
		if delta.length() < SWIPE_THRESHOLD:
			return
		var swipe_dr := 0
		var swipe_dc := 0
		if absf(delta.x) >= absf(delta.y):
			swipe_dc = 1 if delta.x > 0.0 else -1
		else:
			swipe_dr = 1 if delta.y > 0.0 else -1
		# Only trigger swipe if swiping in the direction from tile toward blank
		var n := grid_size if mode == "play" else Puzzle.N
		var idx := int(board.find(value))
		var blank := int(board.find(0))
		var tr := int(idx / n)
		var tc := idx % n
		var br := int(blank / n)
		var bc := blank % n
		var matches_dir := false
		if tr == br and swipe_dr == 0:
			matches_dir = (bc > tc and swipe_dc > 0) or (bc < tc and swipe_dc < 0)
		elif tc == bc and swipe_dc == 0:
			matches_dir = (br > tr and swipe_dr > 0) or (br < tr and swipe_dr < 0)
		if matches_dir:
			_drag_triggered = true
			_down_consumed_tile = value
			_set_word_visible(value, false)
			_on_tile(value)


func _on_tile_down(value: int) -> void:
	if playback and assisted:
		return
	var n := grid_size if mode == "play" else Puzzle.N
	var index := int(board.find(value))
	var blank := int(board.find(0))
	var row := int(index / n)
	var col := index % n
	var blank_row := int(blank / n)
	var blank_col := blank % n
	if row == blank_row or col == blank_col:
		# Movable tile: fire immediately on touch-down for zero release latency!
		_down_consumed_tile = value
		_drag_triggered = true
		_on_tile(value)
	else:
		# Non-movable tile: allow holding to peek English word
		_down_consumed_tile = 0
		_drag_triggered = false
		_set_word_visible(value, true)


func _on_tile_up(value: int) -> void:
	_set_word_visible(value, false)
	if _down_consumed_tile == value:
		_down_consumed_tile = 0
		_drag_triggered = false
		return
	if _drag_triggered:
		_drag_triggered = false
		return
	if playback and assisted or busy:
		return
	# Only show reject feedback for non-movable tile taps; never trigger a second move on release!
	var n := grid_size if mode == "play" else Puzzle.N
	var index := int(board.find(value))
	var blank := int(board.find(0))
	if int(index / n) != int(blank / n) and index % n != blank % n:
		_reject(value)


func _on_tile(value: int) -> void:
	if busy:
		if not playback:
			_queued_tile = value
			_queued_dir = Vector2i.ZERO
		return
	var n := grid_size if mode == "play" else Puzzle.N
	var index := int(board.find(value))
	var blank := int(board.find(0))
	var row := int(index / n)
	var col := index % n
	var blank_row := int(blank / n)
	var blank_col := blank % n
	if row != blank_row and col != blank_col:
		_reject(value)
		return
	_slide_line_parallel(value)


# Slides 1..N-1 tiles in the same row/column toward the blank simultaneously!
func _slide_line_parallel(value: int) -> void:
	var n := grid_size if mode == "play" else Puzzle.N
	var target_idx := int(board.find(value))
	var blank := int(board.find(0))
	var tr := int(target_idx / n)
	var tc := target_idx % n
	var br := int(blank / n)
	var bc := blank % n
	if tr != br and tc != bc:
		return

	var dr := 0
	var dc := 0
	if tr != br:
		dr = 1 if tr > br else -1
	else:
		dc = 1 if tc > bc else -1

	var moving_cells: Array[int] = []
	var cur_r := br + dr
	var cur_c := bc + dc
	while true:
		moving_cells.append(cur_r * n + cur_c)
		if cur_r == tr and cur_c == tc:
			break
		cur_r += dr
		cur_c += dc

	if moving_cells.is_empty():
		return

	# Trigger tactile click + haptics immediately on frame 0 before any array work
	sfx.play_slide(moving_cells.size())

	var prev_rows_complete := _completed_rows_mask(board, n)
	play_token += 1
	var token := play_token
	busy = true
	hint_value = 0
	reject_value = 0

	if mode == "play" and not timer_running and not Puzzle.is_solved(board):
		timer_running = true
	if show_hint:
		_mark_hint_seen()
	note_is_warn = false
	note_text = _idle_note()

	# Push undo snapshots (one per logical single-tile shift so undo steps cleanly)
	var sim := board.duplicate()
	for _k in range(moving_cells.size()):
		undo_stack.append(sim.duplicate())
		Puzzle.move_blank(sim, dr, dc)

	var tween := create_tween()
	tween.set_parallel(true)
	var dur := 0.082 if moving_cells.size() == 1 else 0.10
	for i in range(moving_cells.size()):
		var from_idx: int = moving_cells[i]
		var to_idx: int = blank if i == 0 else moving_cells[i - 1]
		var tile_val := int(board[from_idx])
		var button: Button = tiles[tile_val]
		tween.tween_property(button, "position", _cell_origin(to_idx, n), dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	await tween.finished
	if token != play_token:
		return

	for _k in range(moving_cells.size()):
		var moved_tile := Puzzle.move_blank(board, dr, dc)
		move_count += 1
		history.append("%d. 空格向%s，%d 向%s" % [move_count, _dir_name(dr, dc), moved_tile, _dir_name(-dr, -dc)])
		if history.size() > 18:
			history.pop_front()

	busy = false
	_restyle()
	_refresh()
	_persist_current_play()

	var solved := Puzzle.is_solved(board)
	if solved:
		_on_player_solved()
	else:
		var new_rows_complete := _completed_rows_mask(board, n)
		var newly_cleared_row := -1
		for r in range(n):
			if (new_rows_complete & (1 << r)) != 0 and (prev_rows_complete & (1 << r)) == 0:
				newly_cleared_row = r
				break
		if newly_cleared_row >= 0:
			sfx.play_row_clear()
			_pulse_row(newly_cleared_row, n)
		_drain_queued_input()


func _drain_queued_input() -> void:
	if busy or playback or Puzzle.is_solved(board):
		_queued_tile = 0
		_queued_dir = Vector2i.ZERO
		return
	if _queued_tile > 0:
		var next_tile := _queued_tile
		_queued_tile = 0
		_on_tile(next_tile)
	elif _queued_dir != Vector2i.ZERO:
		var d := _queued_dir
		_queued_dir = Vector2i.ZERO
		_play_steps([{"dr": d.y, "dc": d.x}])


func _completed_rows_mask(b: Array, n: int) -> int:
	var mask := 0
	for r in range(n):
		if Puzzle.is_row_complete(b, r):
			mask |= (1 << r)
	return mask


func _pulse_row(row: int, n: int) -> void:
	var tween := create_tween()
	tween.set_parallel(true)
	for col in range(n):
		var val := int(board[row * n + col])
		if val == 0 or not tiles.has(val):
			continue
		var btn: Button = tiles[val]
		tween.tween_property(btn, "scale", Vector2(1.06, 1.06), 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.chain().tween_property(btn, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func _on_player_solved() -> void:
	timer_running = false
	sfx.play_win()
	if mode != "play":
		return
	var pb_result := {"new_best_moves": false, "new_best_time": false}
	if not used_auto_solve:
		pb_result = save_data.record_win(grid_size, _current_record_key(), move_count, elapsed_sec)
		if is_daily and not daily_date.is_empty():
			save_data.mark_daily_completed(grid_size, daily_date)
	save_data.clear_resume()
	note_is_warn = false
	note_text = _idle_note()
	_refresh()
	_spawn_confetti()
	_show_victory_overlay(pb_result)


func _spawn_confetti() -> void:
	if _confetti_layer == null:
		return
	for c in _confetti_layer.get_children():
		c.queue_free()
	var vp := get_viewport_rect().size
	if vp.x < 100.0:
		return
	var colors := [Color("ff6b35"), Color("fbbf24"), Color("34d399"), Color("38bdf8"), Color("a78bfa"), Color("fb7185")]
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in range(28):
		var dot := ColorRect.new()
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sz := rng.randf_range(8.0, 14.0)
		dot.size = Vector2(sz, sz)
		dot.color = colors[i % colors.size()]
		var start_x := rng.randf_range(vp.x * 0.12, vp.x * 0.88)
		dot.position = Vector2(start_x, -20.0 - rng.randf_range(0.0, 120.0))
		_confetti_layer.add_child(dot)
		var tw := create_tween()
		tw.set_parallel(true)
		var fall_dur := rng.randf_range(0.95, 1.55)
		tw.tween_property(dot, "position", Vector2(start_x + rng.randf_range(-90.0, 90.0), vp.y * rng.randf_range(0.55, 0.92)), fall_dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(dot, "rotation", rng.randf_range(-5.0, 5.0), fall_dur)
		tw.tween_property(dot, "modulate:a", 0.0, 0.35).set_delay(fall_dur - 0.35)
		tw.chain().tween_callback(dot.queue_free)


func _show_victory_overlay(pb_result: Dictionary) -> void:
	_dismiss_victory()
	var overlay := ColorRect.new()
	overlay.name = "VictoryOverlay"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.color = Color(0.08, 0.07, 0.06, 0.45)
	add_child(overlay)
	_victory_overlay = overlay

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(460, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("fbf8f2")
	style.set_corner_radius_all(24)
	style.border_color = Color("d8cebc")
	style.set_border_width_all(2)
	style.shadow_color = Color(0, 0, 0, 0.22)
	style.shadow_size = 20
	style.shadow_offset = Vector2(0, 8)
	style.content_margin_left = 28
	style.content_margin_right = 28
	style.content_margin_top = 26
	style.content_margin_bottom = 26
	card.add_theme_stylebox_override("panel", style)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	card.add_child(vbox)

	var heading := Label.new()
	heading.text = "每日挑战完成！" if is_daily else ("自动演示完成" if used_auto_solve else "还原成功！")
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_override("font", font_bold)
	heading.add_theme_font_size_override("font_size", 32)
	heading.add_theme_color_override("font_color", Color("1b7f4a"))
	vbox.add_child(heading)

	var sub := Label.new()
	var mode_tag: String = "每日一局" if is_daily else str(DIFF_NAMES[DIFF_KEYS.find(diff_key)])
	sub.text = "%d×%d · %s" % [grid_size, grid_size, mode_tag]
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 20)
	sub.add_theme_color_override("font_color", Color("6f665a"))
	vbox.add_child(sub)

	if not used_auto_solve and (bool(pb_result.get("new_best_moves", false)) or bool(pb_result.get("new_best_time", false))):
		var badge := Label.new()
		badge.text = "刷新个人最佳记录！"
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.add_theme_font_override("font", font_bold)
		badge.add_theme_font_size_override("font_size", 20)
		badge.add_theme_color_override("font_color", Color("b45309"))
		vbox.add_child(badge)

	var stats := Label.new()
	stats.text = "步数：%d 步    ·    用时：%s" % [move_count, _format_time(elapsed_sec)]
	stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stats.add_theme_font_override("font", font_bold)
	stats.add_theme_font_size_override("font_size", 24)
	stats.add_theme_color_override("font_color", Color("1d1a17"))
	vbox.add_child(stats)

	var btns := HBoxContainer.new()
	btns.add_theme_constant_override("separation", 12)
	vbox.add_child(btns)

	var again := _action_button("再来一局", Color("9fd4ef"), _on_new_deal)
	again.custom_minimum_size = Vector2(0, 56)
	btns.add_child(again)

	var close_btn := _action_button("查看棋盘", Color("ebe4d7"), _dismiss_victory)
	close_btn.custom_minimum_size = Vector2(0, 56)
	btns.add_child(close_btn)


func _dismiss_victory() -> void:
	if _victory_overlay != null and is_instance_valid(_victory_overlay):
		_victory_overlay.queue_free()
	_victory_overlay = null


func _reject(value: int) -> void:
	sfx.play_reject()
	note_text = "只能滑与空格同一行或同一列的方块。"
	note_is_warn = true
	reject_value = value
	_restyle()
	_refresh()
	var token := play_token
	await get_tree().create_timer(0.85).timeout
	if token != play_token or reject_value != value:
		return
	reject_value = 0
	note_is_warn = false
	note_text = _idle_note()
	_restyle()
	_refresh()


func _on_reset() -> void:
	if busy:
		return
	_load_photo()


func _on_undo() -> void:
	if busy or undo_stack.is_empty():
		return
	board = undo_stack.pop_back()
	move_count = maxi(move_count - 1, 0)
	if not history.is_empty():
		history.pop_back()
	hint_value = 0
	reject_value = 0
	note_is_warn = false
	note_text = "已撤销一步。"
	sfx.play_slide(1)
	_place_tiles()
	_refresh()
	_persist_current_play()


func _on_swap() -> void:
	if busy:
		return
	var at_23 := int(board.find(23))
	var at_24 := int(board.find(24))
	if at_23 < 0 or at_24 < 0:
		return
	undo_stack.append(board.duplicate())
	var button_23: Button = tiles[23]
	var button_24: Button = tiles[24]
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(button_23, "position", _cell_origin(at_24, Puzzle.N), 0.28)
	tween.tween_property(button_24, "position", _cell_origin(at_23, Puzzle.N), 0.28)
	play_token += 1
	var token := play_token
	busy = true
	_set_buttons_disabled(true)
	await tween.finished
	if token != play_token:
		return
	var tmp = board[at_23]
	board[at_23] = board[at_24]
	board[at_24] = tmp
	history.append("拆块：交换 23 和 24（不是滑动）")
	source_text = "已把 23 和 24 拆出来对调"
	note_is_warn = false
	note_text = "这一步把两块拿出来交换，不经过空格。照片局面因此直接变成终态。"
	busy = false
	_set_buttons_disabled(false)
	sfx.play_win()
	_restyle()
	_refresh()


func _on_scramble() -> void:
	if busy:
		return
	play_token += 1
	var token := play_token
	busy = true
	playback = true
	assisted = true
	_set_buttons_disabled(true)
	board = Puzzle.solved_board(Puzzle.N)
	move_count = 0
	undo_stack.clear()
	history.clear()
	source_text = "正在从终态做 8 步合法滑动"
	note_text = "先回到终态，再只沿空格滑动。打乱结果一定可解。"
	_place_tiles()
	_refresh()
	await get_tree().create_timer(0.18).timeout
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var previous_blank := -1
	for _step in range(8):
		if token != play_token:
			return
		var blank := int(board.find(0))
		var options: Array = []
		for move in Puzzle.legal_moves(board):
			var dest := (int(blank / Puzzle.N) + int(move["dr"])) * Puzzle.N + (blank % Puzzle.N + int(move["dc"]))
			if dest == previous_blank:
				continue
			options.append(move)
		if options.is_empty():
			options = Puzzle.legal_moves(board)
		var move: Dictionary = options[rng.randi() % options.size()]
		previous_blank = blank
		var moved := await _animate_step(int(move["dr"]), int(move["dc"]), _step_duration())
		if not moved:
			break
	if token != play_token:
		return
	move_count = 0
	undo_stack.clear()
	history.clear()
	playback = false
	assisted = false
	source_text = "从终态打乱的练习局"
	note_is_warn = false
	note_text = "这 8 步是合法滑动。可以手滑，也可以点自动还原。"
	busy = false
	_set_buttons_disabled(false)
	_refresh()


func _on_solve() -> void:
	if busy:
		return
	if Puzzle.is_solved(board):
		note_text = "已经是终态，没有需要播放的步骤。"
		_refresh()
		return
	if not Puzzle.solvable(board):
		note_text = "这个局面和终态奇偶不同。自动还原不会开始搜索，因为不存在滑动步骤。"
		_refresh()
		return
	used_auto_solve = true
	timer_running = false
	note_text = "正在找还原步骤…"
	note_is_warn = false
	_refresh()
	busy = true
	_set_buttons_disabled(true)
	await get_tree().process_frame
	await get_tree().process_frame
	var result := _solution()
	if not result["ok"]:
		busy = false
		note_is_warn = true
		note_text = "没有找到还原步骤（%s）。" % str(result["reason"])
		_set_buttons_disabled(false)
		_refresh()
		return
	var count: int = result["moves"].size()
	var speed_name := str(SPEED_LABELS[speed_index])
	if bool(result["shortest"]):
		note_text = "找到 %d 步最短解，按%s播放。播放中可调速或停止。" % [count, speed_name]
	else:
		note_text = "按%s演示 %d 步。播放中可调速或停止。" % [speed_name, count]
	_refresh()
	var finished: bool = await _play_steps(result["moves"], true)
	if finished and Puzzle.is_solved(board):
		note_is_warn = false
		note_text = "还原好了。点再来一局，或换一个难度。"
		_refresh()


func _solution() -> Dictionary:
	var n := Puzzle.board_size(board)
	var lower_bound := Puzzle.tile_manhattan(board)
	var max_opt := 24 if n == 3 else 14
	var trigger_lb := 20 if n == 3 else 12
	if lower_bound <= trigger_lb:
		var shortest := Puzzle.solve(board, max_opt)
		if shortest["ok"]:
			shortest["shortest"] = true
			return shortest
	var demo := Puzzle.solve_demo(board)
	demo["shortest"] = false
	return demo


func _on_hint() -> void:
	if busy:
		return
	if Puzzle.is_solved(board):
		note_is_warn = false
		note_text = "已经还原了。"
		_refresh()
		return
	if not Puzzle.solvable(board):
		note_is_warn = true
		note_text = "这局和终态奇偶不同，没有可以走的下一步。"
		_refresh()
		return
	var result := _solution()
	if not result["ok"] or result["moves"].is_empty():
		note_is_warn = true
		note_text = "没有找到下一步。"
		_refresh()
		return
	hint_value = int(result["moves"][0]["tile"])
	note_is_warn = false
	note_text = "蓝框是下一步可以动的 %d。" % hint_value
	_restyle()
	_refresh()


func _play_steps(steps: Array, paced: bool = false) -> bool:
	play_token += 1
	var token := play_token
	busy = true
	playback = true
	assisted = paced
	hint_value = 0
	_set_buttons_disabled(true)
	_restyle()
	_apply_mode()
	for step in steps:
		if token != play_token:
			return false
		var duration := _step_duration() if paced else 0.11
		var moved := await _animate_step(int(step["dr"]), int(step["dc"]), duration)
		if not moved:
			note_text = "这一步会滑出棋盘，已停住。"
			break
		if paced and stop_after > 0:
			stop_after -= 1
			if stop_after == 0:
				_on_stop()
				return false
	if token != play_token:
		return false
	playback = false
	assisted = false
	busy = false
	_set_buttons_disabled(false)
	_refresh()
	if not paced and Puzzle.is_solved(board):
		_on_player_solved()
	elif not paced:
		_drain_queued_input()
	return true


func _animate_step(dr: int, dc: int, duration: float = 0.09) -> bool:
	var n := grid_size if mode == "play" else Puzzle.N
	var blank := int(board.find(0))
	var row := int(blank / n) + dr
	var col := blank % n + dc
	if row < 0 or row >= n or col < 0 or col >= n:
		return false
	var index := row * n + col
	var tile := int(board[index])
	undo_stack.append(board.duplicate())
	if not assisted and mode == "play" and not timer_running and not Puzzle.is_solved(board):
		timer_running = true
	if not assisted and show_hint:
		_mark_hint_seen()
	if not assisted:
		note_is_warn = false
		note_text = _idle_note()
	hint_value = 0
	reject_value = 0
	var button: Button = tiles[tile]
	var tween := create_tween()
	tween.tween_property(button, "position", _cell_origin(blank, n), duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	sfx.play_slide(1)
	await tween.finished
	board[blank] = tile
	board[index] = 0
	move_count += 1
	history.append("%d. 空格向%s，%d 向%s" % [move_count, _dir_name(dr, dc), tile, _dir_name(-dr, -dc)])
	if history.size() > 18:
		history.pop_front()
	_restyle()
	_refresh()
	if not assisted:
		_persist_current_play()
	return true


func _dir_name(dr: int, dc: int) -> String:
	if dr < 0:
		return "上"
	if dr > 0:
		return "下"
	if dc < 0:
		return "左"
	return "右"


func _set_buttons_disabled(disabled: bool) -> void:
	for button in action_buttons:
		if button == speed_button or button == stop_button or button == _verify_speed_button or button == _verify_stop_button:
			continue
		if is_instance_valid(button):
			button.disabled = disabled
	if stop_button != null:
		stop_button.disabled = not playback
	if _verify_stop_button != null:
		_verify_stop_button.disabled = not playback


func _check_for_update() -> void:
	var http := HTTPRequest.new()
	http.timeout = 8.0
	http.use_threads = true
	http.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(http)
	http.request_completed.connect(_on_update_response.bind(http))
	var headers := PackedStringArray([
		"User-Agent: huarongdao",
		"Accept: application/vnd.github+json",
	])
	var err := http.request(RELEASES_API, headers)
	if err != OK:
		http.queue_free()


func _on_update_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, http: HTTPRequest) -> void:
	http.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var data: Dictionary = parsed
	var tag := str(data.get("tag_name", "")).strip_edges()
	if tag.is_empty() or not _is_newer(tag, str(ProjectSettings.get_setting("application/config/version", "0"))):
		return
	if _was_dismissed(tag):
		return
	var url := str(data.get("html_url", "")).strip_edges()
	if not url.is_empty():
		_release_url = url
	_show_update_banner(tag)


func _is_newer(remote: String, local: String) -> bool:
	var a := _semver(remote)
	var b := _semver(local)
	for i in range(3):
		if a[i] > b[i]:
			return true
		if a[i] < b[i]:
			return false
	return false


func _semver(raw: String) -> PackedInt32Array:
	var text := raw.strip_edges()
	if text.begins_with("v") or text.begins_with("V"):
		text = text.substr(1)
	var parts := text.split(".")
	var out := PackedInt32Array()
	for i in range(3):
		out.append(parts[i].to_int() if i < parts.size() else 0)
	return out


func _was_dismissed(tag: String) -> bool:
	var config := ConfigFile.new()
	if config.load(SEEN_PATH) != OK:
		return false
	return str(config.get_value("update", "dismissed", "")) == tag


func _dismiss_update(tag: String) -> void:
	var config := ConfigFile.new()
	config.set_value("update", "dismissed", tag)
	config.save(SEEN_PATH)


func _show_update_banner(tag: String) -> void:
	if _update_bar != null and is_instance_valid(_update_bar):
		_update_bar.queue_free()
	var bar := Panel.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("2c2824")
	style.set_corner_radius_all(12)
	bar.add_theme_stylebox_override("panel", style)
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_left = 16
	bar.offset_right = -16
	bar.offset_top = -84
	bar.offset_bottom = -12
	add_child(bar)
	_update_bar = bar
	_apply_safe_area()

	var open_btn := Button.new()
	open_btn.text = "有新版本 %s　·　点此查看" % tag
	open_btn.focus_mode = Control.FOCUS_NONE
	open_btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	open_btn.offset_right = -56
	open_btn.add_theme_font_override("font", font_bold)
	open_btn.add_theme_font_size_override("font_size", 20)
	open_btn.add_theme_color_override("font_color", Color("f3e2c4"))
	open_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_style_update_button(open_btn, Color("2c2824"))
	open_btn.pressed.connect(_open_release)
	bar.add_child(open_btn)

	var close := Button.new()
	close.text = "×"
	close.focus_mode = Control.FOCUS_NONE
	close.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	close.offset_left = -52
	close.offset_right = -8
	close.offset_top = -22
	close.offset_bottom = 22
	close.add_theme_font_size_override("font_size", 22)
	close.add_theme_color_override("font_color", Color("8a8378"))
	_style_update_button(close, Color("2c2824"))
	close.pressed.connect(_hide_update_banner.bind(bar, tag))
	bar.add_child(close)


func _hide_update_banner(bar: Control, tag: String) -> void:
	_dismiss_update(tag)
	if bar != null and is_instance_valid(bar):
		bar.queue_free()
	if _update_bar == bar:
		_update_bar = null
	_apply_safe_area()


func _open_release() -> void:
	OS.shell_open(_release_url)


func _style_update_button(btn: Button, bg: Color) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.set_corner_radius_all(12)
	btn.add_theme_stylebox_override("normal", normal)
	var hover := StyleBoxFlat.new()
	hover.bg_color = bg.lightened(0.1)
	hover.set_corner_radius_all(12)
	btn.add_theme_stylebox_override("hover", hover)
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = bg.darkened(0.08)
	pressed.set_corner_radius_all(12)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

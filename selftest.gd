extends SceneTree

const Puzzle = preload("res://puzzle.gd")

func _init() -> void:
	if not _run_logic():
		quit(1)
		return
	_check_scene()


func _check_scene() -> void:
	var packed: PackedScene = load("res://main.tscn")
	var game := packed.instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	var verdict := game.find_child("Verdict", true, false)
	if verdict == null:
		push_error("主场景没有判定条")
		quit(1)
		return
	var version_label := game.find_child("VersionLabel", true, false) as Label
	var expected_ver := "v%s" % str(ProjectSettings.get_setting("application/config/version", "")).strip_edges()
	if version_label == null or version_label.text != expected_ver:
		push_error("主场景版本号不对：%s != %s" % [version_label.text if version_label else "<missing>", expected_ver])
		quit(1)
		return
	var text := str(verdict.text)
	if game.mode != "play" or not Puzzle.solvable(game.board) or Puzzle.is_solved(game.board):
		push_error("开局不是可玩的局：%s" % text)
		quit(1)
		return
	if "步数" not in text:
		push_error("对局横幅没有步数：%s" % text)
		quit(1)
		return
	if game.speed_index != 0 or game._step_duration() < 0.25:
		push_error("默认还原速度太快：%s" % str(game._step_duration()))
		quit(1)
		return
	var host_width: float = game.board_host.size.x
	if host_width < 600.0:
		push_error("棋盘区域没有铺开：%s" % str(game.board_host.size))
		quit(1)
		return
	game.get_window().size = Vector2i(820, 1800)
	await process_frame
	await process_frame
	game._layout_board()
	var phone_host: Vector2 = game.board_host.size
	if phone_host.x < 700.0 or phone_host.y < phone_host.x:
		push_error("竖屏窗口没有把宽度留给棋盘：%s" % str(phone_host))
		quit(1)
		return
	# 手机竖屏时棋盘区域又高又窄，宽度决定格子。
	var phone_width := phone_host.x
	game._layout_board()
	var tile_size: Vector2 = game.tiles[1].size
	if absf(tile_size.x - tile_size.y) > 1.0 or tile_size.x < phone_width * 0.17:
		push_error("手机宽度下格子仍然偏小：%s / %s" % [str(tile_size), str(phone_width)])
		quit(1)
		return
	var number_label: Label = game.number_labels[10]
	var number_size := number_label.get_theme_font_size("font_size")
	if float(number_size) < tile_size.x * 0.5:
		push_error("数字字号太小：%s / %s" % [str(number_size), str(tile_size.x)])
		quit(1)
		return
	var word_label: Label = game.word_labels[23]
	var word_size := word_label.get_theme_font_size("font_size")
	if float(word_size) < tile_size.x * 0.1:
		push_error("英文词字号太小：%s" % str(word_size))
		quit(1)
		return
	if word_label.visible:
		push_error("英文词不应该一直显示")
		quit(1)
		return
	game._on_hint()
	var hinted := int(game.hint_value)
	var hinted_at := int(game.board.find(hinted))
	var hinted_blank := int(game.board.find(0))
	if hinted < 1 or hinted > 24:
		push_error("提示没有指出棋子")
		quit(1)
		return
	if int(hinted_at / 5) != int(hinted_blank / 5) and hinted_at % 5 != hinted_blank % 5:
		push_error("提示的棋子不和空格同行列")
		quit(1)
		return
	game._start_deal(100)
	game.stop_after = 1
	await game._on_solve()
	if game.playback or game.busy or Puzzle.is_solved(game.board) or game.move_count < 1:
		push_error("停止后仍在还原或没有走出第一步")
		quit(1)
		return
	if "停下" not in game.note_text:
		push_error("停止没有留下提示：%s" % game.note_text)
		quit(1)
		return
	game._on_speed()
	game._on_speed()
	if game.speed_index != 2 or game._step_duration() > 0.1:
		push_error("速度没有切到快速")
		quit(1)
		return
	game._enter_verify()
	text = str(game.verdict_label.text)
	if "不可解" not in text:
		push_error("照片判定不是不可解：%s" % text)
		quit(1)
		return
	if int(game.board.find(0)) != 24:
		push_error("空格不在右下角")
		quit(1)
		return
	var tile_24: Control = game.tiles[24]
	var tile_23: Control = game.tiles[23]
	if tile_24.position.x >= tile_23.position.x:
		push_error("24 没有排在 23 左边")
		quit(1)
		return
	if game.tiles[21].position.y <= game.tiles[16].position.y:
		push_error("底行没有在第 4 行下面")
		quit(1)
		return
	var step_x: float = game.tiles[2].position.x - game.tiles[1].position.x
	if absf(step_x - (tile_size.x + game.gap_px)) > 1.5:
		push_error("相邻格子间距不对：%s" % str(step_x))
		quit(1)
		return
	await game._animate_step(0, -1)
	var after_left := str(game.stats_label.text)
	if "数字逆序数（不计空格）1" not in after_left or "含空格逆序数 2" not in after_left:
		push_error("向左滑之后的面板不对：%s" % after_left)
		quit(1)
		return
	game._on_reset()
	await game._animate_step(-1, 0)
	var after_up := str(game.stats_label.text)
	if "数字逆序数（不计空格）5" not in after_up or "含空格逆序数 10" not in after_up:
		push_error("向上滑之后的面板不对：%s" % after_up)
		quit(1)
		return
	if "不可解" not in str(game.verdict_label.text):
		push_error("滑动后判定变了：%s" % str(game.verdict_label.text))
		quit(1)
		return
	game._on_reset()
	await game._on_swap()
	if not Puzzle.is_solved(game.board) or "已还原" not in str(game.verdict_label.text):
		push_error("拆块对调后没有还原：%s" % str(game.verdict_label.text))
		quit(1)
		return
	await game._on_scramble()
	if not Puzzle.solvable(game.board) or Puzzle.is_solved(game.board):
		push_error("打乱后不是可解的非终态")
		quit(1)
		return
	await game._on_solve()
	if not Puzzle.is_solved(game.board) or "已还原" not in str(game.verdict_label.text):
		push_error("自动还原没有回到终态：%s" % str(game.verdict_label.text))
		quit(1)
		return

	# v2.0.0: 测试多阶棋盘切换 (3x3 / 4x4)、并行整排滑动、每日一局、计时与通关 PB 弹窗
	game._leave_verify()
	game._on_select_size(3)
	await process_frame
	if game.grid_size != 3 or game.board.size() != 9 or game.tiles.size() != 8:
		push_error("切换到 3x3 失败：%d / %d" % [game.grid_size, game.board.size()])
		quit(1)
		return
	# 构造一个 2 格并行滑动即可还原的 3x3 局：[1,2,3, 4,5,6, 0,7,8] -> 点 8 一次推 2 块归位
	game.board = [1, 2, 3, 4, 5, 6, 0, 7, 8]
	game.move_count = 0
	game.elapsed_sec = 0.0
	game.timer_running = false
	game.used_auto_solve = false
	game._place_tiles()
	game._on_tile(8)
	await create_timer(0.22).timeout
	if not Puzzle.is_solved(game.board) or game.move_count != 2:
		push_error("3x3 整排并行滑动未正确还原：solved=%s moves=%d" % [str(Puzzle.is_solved(game.board)), game.move_count])
		quit(1)
		return
	if game.find_child("VictoryOverlay", true, false) == null:
		push_error("玩家手动还原后未弹出通关战绩卡片")
		quit(1)
		return
	var rec3: Dictionary = game.save_data.get_record(3, game._current_record_key())
	if int(rec3["best_moves"]) != 2 or int(rec3["wins"]) < 1:
		push_error("3x3 最佳记录未写入：%s" % str(rec3))
		quit(1)
		return

	game._on_select_size(4)
	await process_frame
	if game.grid_size != 4 or game.board.size() != 16 or game.tiles.size() != 15:
		push_error("切换到 4x4 失败")
		quit(1)
		return
	game._start_daily()
	await process_frame
	if not game.is_daily or not Puzzle.solvable(game.board) or Puzzle.is_solved(game.board):
		push_error("4x4 每日一局开局异常")
		quit(1)
		return
	game._on_toggle_sound()
	if game.sfx.sound_enabled != false:
		push_error("音效开关切换失败")
		quit(1)
		return
	game._on_toggle_sound()

	# v2.0.2 回归测试：模拟安卓单次点击（button_down -> ScreenTouch -> 动画结束 -> button_up）不会往返滑两次
	game._on_select_size(3)
	await process_frame
	game.board = [1, 2, 3, 4, 5, 6, 7, 0, 8]
	game.move_count = 0
	game._place_tiles()
	game._on_tile_down(7)
	var touch_ev := InputEventScreenTouch.new()
	touch_ev.pressed = true
	touch_ev.position = Vector2(20, 20)
	game._on_tile_gui_input(touch_ev, 7)
	await create_timer(0.14).timeout
	game._on_tile_up(7)
	await create_timer(0.14).timeout
	if game.move_count != 1 or int(game.board.find(7)) != 7:
		push_error("安卓单次点击触发了往返二次滑动：moves=%d pos7=%d" % [game.move_count, int(game.board.find(7))])
		quit(1)
		return

	print("UI_OK ", text.replace("\n", " "))
	quit(0)


func _run_logic() -> bool:
	var photo := Puzzle.photo_board()
	if Puzzle.numbered_inversions(photo) != 1:
		push_error("数字逆序数")
		return false
	if Puzzle.inversions(photo) != 1 or Puzzle.manhattan_blank(photo) != 0:
		push_error("含空格逆序或曼哈顿")
		return false
	if Puzzle.tile_manhattan(photo) != 2 or Puzzle.solvable(photo) or Puzzle.is_solved(photo):
		push_error("照片局面可解性")
		return false
	var refused := Puzzle.solve(photo, 4)
	if refused["ok"] or str(refused["reason"]) != "unsolvable":
		push_error("照片局面没有在搜索前被拒绝")
		return false

	var up := photo.duplicate()
	if Puzzle.move_blank(up, -1, 0) != 20:
		push_error("向上滑动的不是 20")
		return false
	if Puzzle.numbered_inversions(up) != 5 or Puzzle.inversions(up) != 10 or Puzzle.manhattan_blank(up) != 1:
		push_error("向上滑动后的不变量不对")
		return false
	if Puzzle.solvable(up):
		push_error("向上滑动后被判成可解")
		return false

	var left := photo.duplicate()
	if Puzzle.move_blank(left, 0, -1) != 23:
		push_error("向左滑动的不是 23")
		return false
	if Puzzle.numbered_inversions(left) != 1 or Puzzle.inversions(left) != 2 or Puzzle.manhattan_blank(left) != 1:
		push_error("向左滑动后的不变量不对")
		return false

	var swapped := photo.duplicate()
	var at_23 := swapped.find(23)
	var at_24 := swapped.find(24)
	var tmp = swapped[at_23]
	swapped[at_23] = swapped[at_24]
	swapped[at_24] = tmp
	if not Puzzle.is_solved(swapped) or not Puzzle.solvable(swapped):
		push_error("对调 23 和 24 之后不是终态")
		return false

	if not _parity_holds(photo, false):
		return false
	if not _parity_holds(Puzzle.solved_board(), true):
		return false

	var deal_rng := RandomNumberGenerator.new()
	deal_rng.seed = 42
	var deal := Puzzle.shuffled_board(100, deal_rng)
	if not Puzzle.solvable(deal) or Puzzle.is_solved(deal):
		push_error("随机开局不可玩")
		return false
	if Puzzle.tile_manhattan(deal) < 8:
		push_error("随机开局太浅：%d" % Puzzle.tile_manhattan(deal))
		return false
	if not _demo_replays(deal):
		return false
	var photo_demo := Puzzle.solve_demo(photo)
	if photo_demo["ok"] or str(photo_demo["reason"]) != "unsolvable":
		push_error("照片局面被演示解接受了")
		return false
	for seed in [0, 7]:
		var extra := RandomNumberGenerator.new()
		extra.seed = seed
		if not _demo_replays(Puzzle.shuffled_board(100, extra)):
			return false

	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	var board := Puzzle.solved_board()
	var previous_blank := -1
	for _step in range(8):
		var options: Array = []
		var blank := Puzzle.blank_index(board)
		for move in Puzzle.legal_moves(board):
			var dest := (int(blank / 5) + int(move["dr"])) * 5 + (blank % 5 + int(move["dc"]))
			if dest == previous_blank:
				continue
			options.append(move)
		var move: Dictionary = options[rng.randi() % options.size()]
		previous_blank = blank
		Puzzle.move_blank(board, int(move["dr"]), int(move["dc"]))
	if not Puzzle.solvable(board) or Puzzle.is_solved(board):
		push_error("练习打乱没有停在可解的非终态")
		return false
	var started_us := Time.get_ticks_usec()
	var solved := Puzzle.solve(board, 14)
	var elapsed_ms := (Time.get_ticks_usec() - started_us) / 1000.0
	if not solved["ok"]:
		push_error("可解局没有求出解：%s" % str(solved["reason"]))
		return false
	for move in solved["moves"]:
		var tile := Puzzle.move_blank(board, int(move["dr"]), int(move["dc"]))
		if tile != int(move["tile"]):
			push_error("求解步骤和盘面不一致")
			return false
	if not Puzzle.is_solved(board):
		push_error("回放后没有回到终态")
		return false

	# v2.0.0 多阶 (3x3, 4x4) 与每日一局逻辑校验
	for n in [3, 4]:
		var s_rng := RandomNumberGenerator.new()
		s_rng.seed = 100 + n
		var b_n := Puzzle.shuffled_board(40, s_rng, n)
		if not Puzzle.solvable(b_n) or Puzzle.is_solved(b_n):
			push_error("%dx%d 打乱异常" % [n, n])
			return false
		var demo_n := Puzzle.solve_demo(b_n)
		if not demo_n["ok"]:
			push_error("%dx%d 自动还原失败：%s" % [n, n, str(demo_n["reason"])])
			return false
		var replay_n := b_n.duplicate()
		for mv in demo_n["moves"]:
			Puzzle.move_blank(replay_n, int(mv["dr"]), int(mv["dc"]))
		if not Puzzle.is_solved(replay_n):
			push_error("%dx%d 自动还原回放未到终态" % [n, n])
			return false
		# 验证不可解构造（对调最后两块）
		var bad_n := Puzzle.solved_board(n)
		var t_swap = bad_n[n * n - 3]
		bad_n[n * n - 3] = bad_n[n * n - 2]
		bad_n[n * n - 2] = t_swap
		if Puzzle.solvable(bad_n):
			push_error("%dx%d 奇偶不可解局面误判为可解" % [n, n])
			return false
		# 每日一局确定性校验
		var d1 := Puzzle.daily_board(n, "2026-12-07")
		var d2 := Puzzle.daily_board(n, "2026-12-07")
		if d1 != d2 or not Puzzle.solvable(d1) or Puzzle.is_solved(d1):
			push_error("%dx%d 每日一局不一致或不可解" % [n, n])
			return false

	print("LOGIC_OK steps=%d ms=%.1f" % [solved["moves"].size(), elapsed_ms])
	return true


func _demo_replays(start: Array) -> bool:
	var started_us := Time.get_ticks_usec()
	var demo := Puzzle.solve_demo(start)
	var elapsed_ms := (Time.get_ticks_usec() - started_us) / 1000.0
	if not demo["ok"]:
		push_error("随机开局没有演示解：%s" % str(demo["reason"]))
		return false
	var count: int = demo["moves"].size()
	if count < 20 or count > 600:
		push_error("演示步数异常：%d" % count)
		return false
	var replay := start.duplicate()
	for move in demo["moves"]:
		var tile := Puzzle.move_blank(replay, int(move["dr"]), int(move["dc"]))
		if tile != int(move["tile"]):
			push_error("演示步骤和盘面不一致")
			return false
	if not Puzzle.is_solved(replay):
		push_error("演示回放没有回到终态")
		return false
	print("DEMO_OK steps=%d ms=%.1f" % [count, elapsed_ms])
	return true


func _parity_holds(start: Array, expect_solvable: bool) -> bool:
	var board := start.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7 if expect_solvable else 11
	var locked := Puzzle.solvable(board)
	var numbered_parity := Puzzle.numbered_inversions(board) % 2
	if locked != expect_solvable:
		push_error("初始可解性和预期不符")
		return false
	for _step in range(300):
		var moves := Puzzle.legal_moves(board)
		var move: Dictionary = moves[rng.randi() % moves.size()]
		Puzzle.move_blank(board, int(move["dr"]), int(move["dc"]))
		if Puzzle.solvable(board) != locked:
			push_error("含空格不变量被滑动改变")
			return false
		if Puzzle.numbered_inversions(board) % 2 != numbered_parity:
			push_error("数字逆序奇偶被滑动改变")
			return false
	return true

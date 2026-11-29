extends SceneTree
## TEMPORARY integration test (deleted after use).

func _run(mission: Node, good: bool) -> void:
	var bt: BridgeTest = mission.get_node("BridgeTest")
	bt.load_demo(good)
	var tool: BuildTool = mission.get_node("BuildTool")
	print("pieces placed: ", tool.get_pieces().size())
	var before: Dictionary = {}
	for p in tool.get_pieces():
		before[p] = p.global_transform
	await physics_frame
	bt.start_test()
	var frames: int = 0
	while bt.state != BridgeTest.State.FINISHED and frames < 60 * 60:
		await physics_frame
		frames += 1
	print("frames=", frames, " t=", snappedf(bt.elapsed, 0.1), " success=", bt.last_success, " peak=", snappedf(bt.peak_utilization, 0.001))
	print("message: ", bt.last_message)
	print("solver ms avg=", snappedf(bt.solver_ms_total / maxf(bt.solver_runs, 1), 0.001), " max=", snappedf(bt.solver_ms_max, 0.001), " runs=", bt.solver_runs)
	if bt.cart != null:
		print("cart at ", bt.cart.global_position)
	bt.reset()
	await physics_frame
	await physics_frame
	var worst: float = 0.0
	var count: int = 0
	for p in tool.get_pieces():
		count += 1
		worst = maxf(worst, p.global_position.distance_to((before[p] as Transform3D).origin))
		if not p.visible or not p.freeze: print("NOT RESTORED ", p)
	print("after reset: pieces=", count, " (was ", before.size(), ") max pos error m=", worst, " state=", bt.state)

func _init() -> void:
	var mission: Node = load("res://scenes/missions/bridge/bridge_mission.tscn").instantiate()
	root.add_child(mission)
	await physics_frame
	await physics_frame
	print("=== GOOD ===")
	await _run(mission, true)
	print("=== BAD ===")
	await _run(mission, false)
	quit()

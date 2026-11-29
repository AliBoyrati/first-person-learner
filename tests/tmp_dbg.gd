extends SceneTree
func _init() -> void:
	var mission: Node = load("res://scenes/missions/bridge/bridge_mission.tscn").instantiate()
	root.add_child(mission)
	await physics_frame
	var bt: BridgeTest = mission.get_node("BridgeTest")
	bt.load_demo(false)
	await physics_frame
	bt.start_test()
	for i in 1200:
		await physics_frame
		if i % 60 == 0 and bt.cart:
			var c := bt.cart
			print(i, " x=", snappedf(c.global_position.x,0.01), " y=", snappedf(c.global_position.y,0.01), " cols=", c.get_wheel_colliders().map(func(o): return o.get_class() if o else "-"), " loads=", bt._bridge_wheel_loads().size(), " util=", snappedf(bt.current_utilization,0.001))
	quit()

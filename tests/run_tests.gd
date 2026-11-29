extends SceneTree
## Tiny test runner. Run from the project root:
##   tools/godot/godot --headless --script tests/run_tests.gd
## Runs every func test_*() in every tests/test_*.gd file (each file extends
## CaseBase). Prints PASS/FAIL per test; exit code 1 if anything failed.


func _init() -> void:
	var passed: int = 0
	var failed: int = 0
	var dir: DirAccess = DirAccess.open("res://tests")
	var files: Array[String] = []
	for f in dir.get_files():
		if f.begins_with("test_") and f.ends_with(".gd"):
			files.append(f)
	files.sort()
	for f in files:
		var script: GDScript = load("res://tests/" + f)
		var suite: CaseBase = script.new()
		for info in script.get_script_method_list():
			var name: String = info["name"]
			if not name.begins_with("test_"):
				continue
			suite.failures.clear()
			suite.call(name)
			if suite.failures.is_empty():
				passed += 1
				print("PASS  %s::%s" % [f, name])
			else:
				failed += 1
				print("FAIL  %s::%s" % [f, name])
				for msg in suite.failures:
					print("        " + msg)
	print("\n%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

class_name CaseBase
extends RefCounted
## Base class for test files: collects failed checks. The runner
## (run_tests.gd) clears `failures` before each test_* function.

var failures: Array[String] = []


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


## Passes when |actual - expected| <= tolerance (absolute).
func check_near(actual: float, expected: float, tolerance: float, message: String) -> void:
	if absf(actual - expected) > tolerance:
		failures.append("%s: got %s, expected %s +- %s" % [message, actual, expected, tolerance])


## Passes when actual is within rel (e.g. 0.01 = 1 %) of expected.
func check_rel(actual: float, expected: float, rel: float, message: String) -> void:
	check_near(actual, expected, absf(expected) * rel, message)

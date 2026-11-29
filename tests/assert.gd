class_name YXTestAssert
extends RefCounted
## 极简断言器：不依赖第三方测试插件，失败时返回非零退出码。

var passed: int = 0
var failures: Array[String] = []

func check(condition: bool, test_name: String) -> void:
	if condition:
		passed += 1
		print("[PASS] ", test_name)
	else:
		failures.append(test_name)
		push_error("[FAIL] " + test_name)

func equal(actual: Variant, expected: Variant, test_name: String) -> void:
	check(actual == expected, "%s（期望 %s，实际 %s）" % [test_name, str(expected), str(actual)])

func not_null(value: Variant, test_name: String) -> void:
	check(value != null, test_name)

func has_error_containing(errors: Array[String], fragment: String, test_name: String) -> void:
	for message in errors:
		if message.contains(fragment):
			check(true, test_name)
			return
	check(false, "%s（未找到错误片段：%s）" % [test_name, fragment])

func finish() -> int:
	print("----------------------------------------")
	print("断言通过：%d；失败：%d" % [passed, failures.size()])
	return 0 if failures.is_empty() else 1

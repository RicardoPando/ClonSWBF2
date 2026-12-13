extends SceneTree

func _initialize() -> void:
	var paths: Array[String] = [
		"res://client/scenes/ClientWorld.tscn",
		"res://server/core/ServerWorld.tscn",
		"res://server/infantry/AuthoritativeInfantryBody.tscn",
		"res://client/ui/deploy/DeployMenu.tscn",
		"res://client/ui/hud/TacticalHUD.tscn",
		"res://client/ui/hud/InfantryHUD.tscn",
	]
	var ok: bool = true
	for p: String in paths:
		var res: Resource = load(p)
		if res == null:
			print("FAIL load: ", p)
			ok = false
			continue
		var inst: Node = (res as PackedScene).instantiate()
		if inst == null:
			print("FAIL instantiate: ", p)
			ok = false
		else:
			print("OK ", p, " -> ", inst.name)
			inst.free()
	quit(0 if ok else 1)

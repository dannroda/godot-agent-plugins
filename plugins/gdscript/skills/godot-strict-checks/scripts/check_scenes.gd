extends SceneTree
## Checks the signal connections saved in a Godot 4 project's scenes, without
## running them: connections to methods or signals that don't exist, and scenes
## that don't load. Broken paths, uids and orphan .uid/.import files are
## check_godot_project.py's job (godot-nodes-scenes); scenes with a missing
## dependency are skipped here and counted.
##   godot --headless --path PROJECT --script check_scenes.gd
## Import the project once first (godot --headless --import --path PROJECT).
## Skips addons/, hidden folders and folders with a .gdignore. Prints one line
## per problem and exits 1 if any.

var problems := 0


func _initialize() -> void:
	var skipped := 0
	for path in _scenes("res://"):
		if _dependencies_resolve(path):
			_check_scene(path)
		else:
			skipped += 1
	if skipped > 0:
		print("%d scene(s) skipped: a dependency is missing (run check_godot_project.py)" % skipped)
	print("%d problem(s)" % problems)
	quit(1 if problems > 0 else 0)


func _scenes(dir: String) -> PackedStringArray:
	var found := PackedStringArray()
	if FileAccess.file_exists(dir.path_join(".gdignore")):
		return found  # Godot doesn't import these folders either
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with(".") and dir.path_join(sub) != "res://addons":
			found.append_array(_scenes(dir.path_join(sub)))
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() in ["tscn", "scn"]:
			found.append(dir.path_join(file))
	return found


## Loading a scene with a missing dependency only adds errors to the output.
func _dependencies_resolve(path: String) -> bool:
	# Each entry is "uid://…::Type::res://…" (or a bare path in old files).
	for entry in ResourceLoader.get_dependencies(path):
		var parts := entry.split("::")
		var dep := parts[parts.size() - 1]
		var uid := ResourceUID.text_to_id(parts[0]) if parts[0].begins_with("uid://") else ResourceUID.INVALID_ID
		if not ResourceLoader.exists(dep) and not (uid != ResourceUID.INVALID_ID and ResourceUID.has_id(uid)):
			return false
	return true


func _check_scene(path: String) -> void:
	var scene := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if scene == null:
		_report(path, "scene-load", "doesn't load as a PackedScene")
		return
	var state := scene.get_state()
	for c in state.get_connection_count():
		var source := _node_class(state, state.get_connection_source(c))
		var target := _node_class(state, state.get_connection_target(c))
		var sig := state.get_connection_signal(c)
		var method := state.get_connection_method(c)
		if not source.is_empty() and not _has(source, sig, true):
			_report(path, "missing-signal", "%s has no signal %s" % [state.get_connection_source(c), sig])
		if not target.is_empty() and not _has(target, method, false):
			_report(path, "missing-method", "%s.%s → %s has no method %s()" % [state.get_connection_source(c), sig, state.get_connection_target(c), method])


## The node's script and engine class, or {} when this scene can't tell
## (a node inside an instanced or inherited scene, or a script in another language).
func _node_class(state: SceneState, node_path: NodePath) -> Dictionary:
	# Connections say "Timer"; the node list says "./Timer".
	var wanted := "." if node_path == NodePath(".") else "./" + str(node_path)
	for i in state.get_node_count():
		if str(state.get_node_path(i)) != wanted:
			continue
		for p in state.get_node_property_count(i):
			if state.get_node_property_name(i, p) == &"script":
				var script := state.get_node_property_value(i, p) as GDScript
				return {"script": script, "type": script.get_instance_base_type()} if script else {}
		var instance := state.get_node_instance(i)
		if instance:
			return _node_class(instance.get_state(), NodePath("."))
		var type := state.get_node_type(i)
		return {"type": type} if not type.is_empty() else {}
	return {}


func _has(info: Dictionary, member: StringName, is_signal: bool) -> bool:
	var script := info.get("script") as GDScript
	while script:
		if is_signal and script.has_script_signal(member):
			return true
		if not is_signal and script.get_script_method_list().any(func(m: Dictionary) -> bool: return m.name == member):
			return true
		script = script.get_base_script() as GDScript
	var type: StringName = info.type
	return ClassDB.class_has_signal(type, member) if is_signal else ClassDB.class_has_method(type, member)


func _report(path: String, rule: String, message: String) -> void:
	print("%s: %s: %s" % [path, rule, message])
	problems += 1

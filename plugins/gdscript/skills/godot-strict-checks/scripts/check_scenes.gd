extends SceneTree
## Checks the scenes and resources of a Godot 4 project without running them:
## signal connections to methods or signals that don't exist, dependencies that
## don't resolve, scenes that don't load, and .uid or .import files whose source is gone.
##   godot --headless --path PROJECT --script check_scenes.gd
## Import the project once first (godot --headless --import --path PROJECT).
## Skips addons/, .godot/ and folders with a .gdignore. Prints one line per problem and exits 1 if any.

const SKIP := ["res://addons", "res://.godot"]
const SIDECARS := [".uid", ".import"]

var problems := 0


func _initialize() -> void:
	for path in _files("res://"):
		var resolved := true
		if path.get_extension() in ["tscn", "scn", "tres", "res"]:
			resolved = _check_dependencies(path)
		if resolved and path.get_extension() in ["tscn", "scn"]:
			_check_scene(path)
		for sidecar: String in SIDECARS:
			if path.ends_with(sidecar) and not FileAccess.file_exists(path.trim_suffix(sidecar)):
				_report(path, "orphan-sidecar", "its source file is gone: delete it, or move it back beside the file")
	print("%d problem(s)" % problems)
	quit(1 if problems > 0 else 0)


func _files(dir: String) -> PackedStringArray:
	var found := PackedStringArray()
	if FileAccess.file_exists(dir.path_join(".gdignore")):
		return found  # Godot doesn't import these folders either
	for sub in DirAccess.get_directories_at(dir):
		var path := dir.path_join(sub)
		if path not in SKIP:
			found.append_array(_files(path))
	for file in DirAccess.get_files_at(dir):
		found.append(dir.path_join(file))
	return found


## Returns false if a dependency is missing (loading the file would only add errors).
func _check_dependencies(path: String) -> bool:
	var resolved := true
	# Each entry is "uid://…::Type::res://…" (or a bare path in old files).
	for entry in ResourceLoader.get_dependencies(path):
		var parts := entry.split("::")
		var dep := parts[parts.size() - 1]
		if ResourceLoader.exists(dep) or FileAccess.file_exists(dep):
			continue
		var uid := ResourceUID.text_to_id(parts[0]) if parts[0].begins_with("uid://") else ResourceUID.INVALID_ID
		if uid != ResourceUID.INVALID_ID and ResourceUID.has_id(uid):
			continue  # the file moved but its uid still finds it; the editor fixes the path on the next save
		_report(path, "missing-dependency", "%s doesn't exist and no uid points to it" % dep)
		resolved = false
	return resolved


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

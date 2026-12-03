extends SceneTree
## Loads every GDScript file of the project, with its autoloads, global classes
## and warning levels, and reports the ones that don't compile. Used by
## check_project.py, which reads the markers on stderr.
##   godot --headless --path PROJECT --script compile_scripts.gd
## Skips addons/, hidden folders (.godot/) and folders with a .gdignore.
## Loading runs no _ready() or _init(), but static variable initializers do run.


func _initialize() -> void:
	var own := (get_script() as Script).resource_path
	var broken := 0
	var files := _scripts("res://")
	for path in files:
		if path == own:
			continue
		printerr("CHECK ", path)  # errors for this file follow on stderr, in order
		var script := load(path) as Script
		if script == null or not (script.can_instantiate() or script.is_abstract()):
			printerr("BROKEN ", path)
			broken += 1
	print("%d of %d scripts failed" % [broken, files.size()])
	quit(1 if broken > 0 else 0)


func _scripts(dir: String) -> PackedStringArray:
	var found := PackedStringArray()
	if FileAccess.file_exists(dir.path_join(".gdignore")):
		return found
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() == "gd":
			found.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		if not sub.begins_with(".") and dir.path_join(sub) != "res://addons":
			found.append_array(_scripts(dir.path_join(sub)))
	return found

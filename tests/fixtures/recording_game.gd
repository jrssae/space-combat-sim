class_name RecordingGame
extends "res://src/autoload/game.gd"
## A `Game` for menu tests: it is never added to the tree (so it registers nothing on the console) and changes no scene. It
## records what the menus asked of it, and answers `play` with `refusal` ("" accepts).

var played: Array[Dictionary] = []
var restarts: int = 0
var retries: int = 0
var checkpoint_retries: int = 0
var restarted_from: Dictionary = {}
var continued: Array[Array] = []
var menus_shown: int = 0
## The page and the option in focus the last menu was asked to open on.
var menu_page: StringName = &""
var menu_focus: StringName = &""
var refusal: String = ""
## What the loading screen handed over, and why a load failed.
var loaded: Array[PackedScene] = []
var failures: Array[String] = []


func play(request: Dictionary, _checkpoint: Dictionary = {}) -> String:
	played.append(request)
	return refusal


func restart(checkpoint: Dictionary = {}) -> String:
	restarts += 1
	restarted_from = checkpoint
	return refusal


func continue_mission(mission_id: StringName, step: StringName) -> String:
	continued.append([mission_id, step])
	return refusal


func retry(from_checkpoint: bool = false) -> String:
	retries += 1
	checkpoint_retries += 1 if from_checkpoint else 0
	return refusal


func show_front_end(page: StringName = &"", focus: StringName = &"") -> void:
	menus_shown += 1
	menu_page = page
	menu_focus = focus


func finish_loading(packed: PackedScene) -> void:
	loaded.append(packed)


func fail_loading(reason: String) -> void:
	failures.append(reason)

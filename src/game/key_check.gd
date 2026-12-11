class_name KeyCheck
extends RefCounted
## Refuses a scenario block that carries a key its loader does not read, so a typo fails loudly instead of being ignored.


## "" when every key of `block` is in `allowed`, else an error naming `where` (the file and the block's path), the bad key and
## the keys that are accepted.
static func problem(block: Dictionary, allowed: Array, where: String) -> String:
	var names := PackedStringArray()
	for key: Variant in allowed:
		names.append(str(key))
	for key: Variant in block:
		if not names.has(str(key)):
			return "%s: unknown key '%s' (allowed: %s)" % [where, str(key), ", ".join(names)]
	return ""

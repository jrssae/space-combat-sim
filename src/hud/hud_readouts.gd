class_name HudReadouts
extends RefCounted
## The speed readout's texts, built from a `HudFrame`: the angles off the nose, the reference point and the altitude, wrapped to a width.

## "H +12.5  V -3.0" (degrees off the nose, horizontal then vertical), or dashes when the ship is not moving.
static func angles_text(f: HudFrame) -> String:
	if not f.velocity_angles_valid:
		return "H ---    V ---"
	return "H %+.1f°   V %+.1f°" % [f.velocity_h_deg, f.velocity_v_deg]


## "REF BABYLON 5  3.20 km  +450 m/s": what the speed is read against (its name explains a jump in the speed when it
## changes), the distance to it and the speed at which it is closing (+) or opening (-).
static func reference_text(f: HudFrame) -> String:
	var named: String = "REF %s  " % f.reference_name if not f.reference_name.is_empty() else "REF "
	return "%s%s  %s" % [named, range_text(f.reference_range_m), closing_text(f.reference_closing_mps)]


## "ALT 412 km": the height above the body the ship is near, "" when none is near.
static func altitude_text(f: HudFrame) -> String:
	if not f.altitude_valid:
		return ""
	return "ALT %s" % range_text(f.altitude_m)


## The REF and ALT readout as lines no wider than `max_width` (0: unlimited): the REF text on one line when it fits, else
## split into its name and its distance and speed, with a long name wrapped by words; then the ALT line.
static func readout_lines(f: HudFrame, font: Font, size: float, max_width: float) -> PackedStringArray:
	var lines := PackedStringArray()
	if f.reference_valid:
		var whole: String = reference_text(f)
		if max_width <= 0.0 or GameFonts.line_width(font, whole, HudBrush.px_of(size)) <= max_width:
			lines.append(whole)
		else:
			if not f.reference_name.is_empty():
				lines.append_array(wrap_words("REF %s" % f.reference_name, font, size, max_width))
			lines.append("%s%s  %s" % ["" if not f.reference_name.is_empty() else "REF ", range_text(f.reference_range_m), closing_text(f.reference_closing_mps)])
	if f.altitude_valid:
		lines.append(altitude_text(f))
	return lines


static func wrap_words(text: String, font: Font, size: float, max_width: float) -> PackedStringArray:
	var lines := PackedStringArray()
	var current: String = ""
	for word: String in text.split(" ", false):
		var tried: String = word if current.is_empty() else current + " " + word
		if not current.is_empty() and GameFonts.line_width(font, tried, HudBrush.px_of(size)) > max_width:
			lines.append(current)
			current = word
		else:
			current = tried
	if not current.is_empty():
		lines.append(current)
	return lines


## A closing speed with its sign, which a speed that rounds to zero has none of: `+450 m/s`, `0 m/s`.
static func closing_text(mps: float) -> String:
	var whole: int = roundi(mps)
	return "%+d m/s" % whole if whole != 0 else "0 m/s"


## Whose the target is, and who gives the lock on it.
static func target_who_line(f: HudFrame) -> String:
	return "  ".join(Array([f.target_iff, f.target_lock_note]).filter(func(part: String) -> bool: return not part.is_empty()))


## The target's range, and how fast it closes, or that there is no lock to tell it by. With an approach cue under it the cue says how fast.
static func target_range_line(f: HudFrame) -> String:
	var ranged: String = range_text(f.target_range_m)
	if f.cue_present:
		return ranged
	return "%s  %s" % [ranged, closing_text(f.target_closing_mps) if f.target_locked else HudLockNote.NO_LOCK]


static func range_text(range_m: float) -> String:
	return "%.2f km" % (range_m / 1000.0) if range_m >= 1000.0 else "%.0f m" % range_m

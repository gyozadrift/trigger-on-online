# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const NAVY := Color("#101c2a")
const PANEL := Color("#162737")
const SURFACE := Color("#23384a")
const LINE := Color("#395263")
const INK := Color("#f1f4e9")
const MUTED := Color("#b1c3c9")
const MINT := Color("#78e9be")
static var bold: SystemFont

static func japanese_font(weight: int) -> FontVariation:
	var variation := FontVariation.new()
	variation.base_font = load("res://client/fonts/lobby-ja.ttf")
	variation.variation_opentype = {2003265652: weight} # OpenType wght axis
	return variation

static func display_font() -> SystemFont:
	if not bold:
		bold = SystemFont.new()
		bold.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
		bold.font_weight = 700
		bold.fallbacks = [japanese_font(700)]
	return bold

static func box(fill: Color, edge: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 12
	style.content_margin_right = 12
	return style

static func menu_theme() -> Theme:
	var theme := Theme.new()
	var body := SystemFont.new()
	body.font_names = PackedStringArray(["Segoe UI", "Arial"])
	body.fallbacks = [japanese_font(450)]
	theme.default_font = body
	theme.default_font_size = 18
	theme.set_color("font_color", "Label", INK)
	theme.set_type_variation("DisplayLabel", "Label")
	theme.set_font("font", "DisplayLabel", display_font())
	theme.set_type_variation("MutedLabel", "Label")
	theme.set_color("font_color", "MutedLabel", MUTED)
	theme.set_type_variation("PrimaryButton", "Button")
	var focus := box(Color.TRANSPARENT, INK)
	focus.set_border_width_all(2)
	for kind in ["Button", "OptionButton", "PrimaryButton"]:
		var primary: bool = kind == "PrimaryButton"
		var fill := MINT if primary else SURFACE
		theme.set_font("font", kind, display_font())
		theme.set_font_size("font_size", kind, 19)
		theme.set_stylebox("normal", kind, box(fill, MINT if primary else LINE))
		theme.set_stylebox("hover", kind, box(fill.lightened(0.12), MINT))
		theme.set_stylebox("pressed", kind, box(fill.darkened(0.14), MINT))
		theme.set_stylebox("disabled", kind, box(PANEL, LINE))
		theme.set_stylebox("focus", kind, focus)
		for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			theme.set_color(key, kind, NAVY if primary else INK)
	theme.set_stylebox("panel", "PopupMenu", box(PANEL, LINE))
	theme.set_stylebox("hover", "PopupMenu", box(SURFACE, MINT))
	theme.set_stylebox("panel", "PanelContainer", box(PANEL, LINE))
	theme.set_stylebox("normal", "LineEdit", box(SURFACE, LINE))
	theme.set_stylebox("focus", "LineEdit", focus)
	return theme

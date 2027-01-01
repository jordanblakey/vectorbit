class_name VectorscopePalette
extends Resource
## Named color palettes for the Vectorscope Hologram render system.

@export var palette_name: String = "Hologram"
@export var background: Color = Color(0.024, 0.032, 0.044, 1.0)
@export var primary: Color = Color(0.28, 0.91, 1.0, 1.0)       # Electric cyan
@export var secondary: Color = Color(0.88, 0.25, 0.98, 1.0)    # Neon magenta / violet
@export var accent: Color = Color(1.0, 0.62, 0.24, 1.0)        # Warm amber / orange
@export var quaternary: Color = Color(0.45, 0.62, 1.0, 1.0)    # Periwinkle / indigo
@export var grid: Color = Color(0.18, 0.36, 0.44, 0.35)        # Subtle blueprint grid
@export var text: Color = Color(0.78, 0.86, 0.90, 0.92)        # Lower-key monospaced text


static func create_palette(
	p_name: String,
	p_bg: Color,
	p_primary: Color,
	p_secondary: Color,
	p_accent: Color,
	p_quat: Color,
	p_grid: Color,
	p_text: Color
) -> VectorscopePalette:
	var p := VectorscopePalette.new()
	p.palette_name = p_name
	p.background = p_bg
	p.primary = p_primary
	p.secondary = p_secondary
	p.accent = p_accent
	p.quaternary = p_quat
	p.grid = p_grid
	p.text = p_text
	return p


static func get_builtins() -> Array[VectorscopePalette]:
	return [
		create_palette(
			"Jordan 4",
			Color("090d11ff"), # Deep slate-navy CRT void
			Color("2c0073ff"), # Deep ultraviolet indigo
			Color("0062ffff"), # Electric cobalt blue
			Color("ff5900ff"), # Signal neon orange
			Color("00c997ff"), # Phosphor mint-teal
			Color("478aa352"),
			Color("d9fff9eb")
		),
		create_palette(
			"Hologram",
			Color(0.036, 0.050, 0.066, 1.0), # Rich dark slate-navy void
			Color(0.28, 0.91, 1.0, 1.0),     # Cyan
			Color(0.88, 0.28, 0.98, 1.0),    # Magenta
			Color(1.0, 0.62, 0.24, 1.0),     # Amber
			Color(0.38, 0.54, 1.0, 1.0),     # Indigo blue
			Color(0.28, 0.54, 0.64, 0.32),
			Color(0.80, 0.88, 0.92, 0.92)
		),
		create_palette(
			"December",
			Color(0.072, 0.036, 0.088, 1.0), # Deep plum CRT void
			Color(0.28, 0.96, 1.0, 1.0),     # Cyan globe highlight
			Color(0.82, 0.20, 0.96, 1.0),    # Magenta prism ribbon
			Color(1.0, 0.26, 0.36, 1.0),     # Coral red dashed orbit
			Color(0.46, 0.94, 0.30, 1.0),    # Acid lime dashed orbit
			Color(0.48, 0.32, 0.62, 0.28),
			Color(0.86, 0.82, 0.94, 0.90)
		),
		create_palette(
			"Amber HUD",
			Color(0.035, 0.024, 0.018, 1.0),
			Color(1.0, 0.58, 0.18, 1.0),     # Phosphor amber
			Color(1.0, 0.28, 0.18, 1.0),     # Signal red-orange
			Color(1.0, 0.82, 0.38, 1.0),     # Warm gold
			Color(0.55, 0.85, 0.72, 1.0),    # Muted teal contrast
			Color(0.55, 0.32, 0.16, 0.24),
			Color(0.92, 0.82, 0.68, 0.90)
		),
		create_palette(
			"Phosphor Green",
			Color(0.016, 0.032, 0.024, 1.0),
			Color(0.30, 1.0, 0.56, 1.0),     # P31 oscilloscope green
			Color(0.18, 0.88, 0.92, 1.0),    # Cool cyan
			Color(0.76, 1.0, 0.34, 1.0),     # Chartreuse
			Color(0.16, 0.62, 0.44, 1.0),    # Deep phosphor
			Color(0.16, 0.46, 0.28, 0.24),
			Color(0.74, 0.92, 0.80, 0.90)
		),
		create_palette(
			"OVA Triad",
			Color("050404ff"), # Warm void CRT black
			Color("00ff88ff"), # Phosphor green
			Color("ff384cff"), # Crimson laser red
			Color("ffae1aff"), # Amber gold
			Color("ffd27dff"), # Warm pale gold
			Color("ff384c38"), # Subtle crimson CRT grid
			Color("d9fff0eb")  # Mint-tinted phosphor text
		),
	]

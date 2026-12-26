class_name VectorscopeFont
extends RefCounted
## Single-stroke geometric vector font drawn directly through VectorscopeRenderer.
## Every glyph is defined as arrays of polylines in normalized [0..1] x [0..1] space
## (x=0 left, x=1 right, y=0 top, y=1 bottom) so letters share the exact beam weight,
## glow halo, flicker, chromatic aberration, and bloom of the 3D scene.

const GLYPHS := {
	"A": [[[0.0, 1.0], [0.5, 0.0], [1.0, 1.0]], [[0.2, 0.65], [0.8, 0.65]]],
	"B": [[[0.0, 1.0], [0.0, 0.0], [0.7, 0.0], [0.9, 0.15], [0.9, 0.35], [0.7, 0.48], [0.0, 0.48]], [[0.7, 0.48], [1.0, 0.62], [1.0, 0.85], [0.75, 1.0], [0.0, 1.0]]],
	"C": [[[1.0, 0.18], [0.8, 0.0], [0.22, 0.0], [0.0, 0.22], [0.0, 0.78], [0.22, 1.0], [0.8, 1.0], [1.0, 0.82]]],
	"D": [[[0.0, 1.0], [0.0, 0.0], [0.65, 0.0], [1.0, 0.28], [1.0, 0.72], [0.65, 1.0], [0.0, 1.0]]],
	"E": [[[1.0, 0.0], [0.0, 0.0], [0.0, 1.0], [1.0, 1.0]], [[0.0, 0.48], [0.75, 0.48]]],
	"F": [[[1.0, 0.0], [0.0, 0.0], [0.0, 1.0]], [[0.0, 0.48], [0.75, 0.48]]],
	"G": [[[1.0, 0.18], [0.8, 0.0], [0.22, 0.0], [0.0, 0.22], [0.0, 0.78], [0.22, 1.0], [0.85, 1.0], [1.0, 0.82], [1.0, 0.52], [0.55, 0.52]]],
	"H": [[[0.0, 0.0], [0.0, 1.0]], [[1.0, 0.0], [1.0, 1.0]], [[0.0, 0.48], [1.0, 0.48]]],
	"I": [[[0.2, 0.0], [0.8, 0.0]], [[0.5, 0.0], [0.5, 1.0]], [[0.2, 1.0], [0.8, 1.0]]],
	"J": [[[0.85, 0.0], [0.85, 0.78], [0.62, 1.0], [0.25, 1.0], [0.0, 0.78]]],
	"K": [[[0.0, 0.0], [0.0, 1.0]], [[1.0, 0.0], [0.0, 0.55], [1.0, 1.0]]],
	"L": [[[0.0, 0.0], [0.0, 1.0], [1.0, 1.0]]],
	"M": [[[0.0, 1.0], [0.0, 0.0], [0.5, 0.58], [1.0, 0.0], [1.0, 1.0]]],
	"N": [[[0.0, 1.0], [0.0, 0.0], [1.0, 1.0], [1.0, 0.0]]],
	"O": [[[0.22, 0.0], [0.78, 0.0], [1.0, 0.22], [1.0, 0.78], [0.78, 1.0], [0.22, 1.0], [0.0, 0.78], [0.0, 0.22], [0.22, 0.0]]],
	"P": [[[0.0, 1.0], [0.0, 0.0], [0.78, 0.0], [1.0, 0.16], [1.0, 0.36], [0.78, 0.52], [0.0, 0.52]]],
	"Q": [[[0.22, 0.0], [0.78, 0.0], [1.0, 0.22], [1.0, 0.78], [0.78, 1.0], [0.22, 1.0], [0.0, 0.78], [0.0, 0.22], [0.22, 0.0]], [[0.6, 0.68], [1.05, 1.08]]],
	"R": [[[0.0, 1.0], [0.0, 0.0], [0.78, 0.0], [1.0, 0.16], [1.0, 0.36], [0.78, 0.52], [0.0, 0.52]], [[0.55, 0.52], [1.0, 1.0]]],
	"S": [[[1.0, 0.16], [0.8, 0.0], [0.2, 0.0], [0.0, 0.16], [0.0, 0.34], [0.2, 0.48], [0.8, 0.52], [1.0, 0.66], [1.0, 0.84], [0.8, 1.0], [0.2, 1.0], [0.0, 0.84]]],
	"T": [[[0.0, 0.0], [1.0, 0.0]], [[0.5, 0.0], [0.5, 1.0]]],
	"U": [[[0.0, 0.0], [0.0, 0.78], [0.22, 1.0], [0.78, 1.0], [1.0, 0.78], [1.0, 0.0]]],
	"V": [[[0.0, 0.0], [0.5, 1.0], [1.0, 0.0]]],
	"W": [[[0.0, 0.0], [0.2, 1.0], [0.5, 0.45], [0.8, 1.0], [1.0, 0.0]]],
	"X": [[[0.0, 0.0], [1.0, 1.0]], [[1.0, 0.0], [0.0, 1.0]]],
	"Y": [[[0.0, 0.0], [0.5, 0.5], [1.0, 0.0]], [[0.5, 0.5], [0.5, 1.0]]],
	"Z": [[[0.0, 0.0], [1.0, 0.0], [0.0, 1.0], [1.0, 1.0]]],
	"0": [[[0.22, 0.0], [0.78, 0.0], [1.0, 0.22], [1.0, 0.78], [0.78, 1.0], [0.22, 1.0], [0.0, 0.78], [0.0, 0.22], [0.22, 0.0]], [[0.15, 0.85], [0.85, 0.15]]],
	"1": [[[0.28, 0.18], [0.55, 0.0], [0.55, 1.0]], [[0.25, 1.0], [0.85, 1.0]]],
	"2": [[[0.0, 0.2], [0.22, 0.0], [0.78, 0.0], [1.0, 0.2], [1.0, 0.4], [0.0, 1.0], [1.0, 1.0]]],
	"3": [[[0.0, 0.15], [0.22, 0.0], [0.8, 0.0], [1.0, 0.2], [1.0, 0.36], [0.72, 0.48], [0.42, 0.48]], [[0.72, 0.48], [1.0, 0.62], [1.0, 0.82], [0.8, 1.0], [0.22, 1.0], [0.0, 0.85]]],
	"4": [[[0.8, 1.0], [0.8, 0.0], [0.0, 0.68], [1.0, 0.68]]],
	"5": [[[1.0, 0.0], [0.0, 0.0], [0.0, 0.45], [0.78, 0.45], [1.0, 0.62], [1.0, 0.82], [0.78, 1.0], [0.2, 1.0], [0.0, 0.85]]],
	"6": [[[0.92, 0.12], [0.72, 0.0], [0.25, 0.0], [0.0, 0.28], [0.0, 0.8], [0.22, 1.0], [0.78, 1.0], [1.0, 0.8], [1.0, 0.6], [0.78, 0.45], [0.0, 0.45]]],
	"7": [[[0.0, 0.0], [1.0, 0.0], [0.35, 1.0]]],
	"8": [[[0.22, 0.48], [0.0, 0.34], [0.0, 0.16], [0.22, 0.0], [0.78, 0.0], [1.0, 0.16], [1.0, 0.34], [0.78, 0.48], [0.22, 0.48], [0.0, 0.64], [0.0, 0.84], [0.22, 1.0], [0.78, 1.0], [1.0, 0.84], [1.0, 0.64], [0.78, 0.48]]],
	"9": [[[1.0, 0.52], [0.22, 0.52], [0.0, 0.38], [0.0, 0.18], [0.22, 0.0], [0.78, 0.0], [1.0, 0.18], [1.0, 0.78], [0.78, 1.0], [0.22, 1.0], [0.05, 0.88]]],
	"-": [[[0.15, 0.5], [0.85, 0.5]]],
	"/": [[[0.15, 1.0], [0.85, 0.0]]],
	".": [[[0.45, 0.92], [0.55, 0.92], [0.55, 1.0], [0.45, 1.0], [0.45, 0.92]]],
	"!": [[[0.5, 0.0], [0.5, 0.68]], [[0.5, 0.88], [0.5, 1.0]]],
}


## Draws centered single-stroke vector text in 2D screen space.
## `trim_end` (0..1) draws strokes on left-to-right; `trim_start` (0..1) erases them
## left-to-right in the same direction for a crisp vectorscope draw-through effect.
static func draw_text_centered(
	r: VectorscopeRenderer,
	text: String,
	center: Vector2,
	char_height: float,
	char_width_ratio: float,
	spacing_ratio: float,
	color: Color,
	width_mult: float = 0.85,
	trim_end: float = 1.0,
	trim_start: float = 0.0
) -> void:
	var upper := text.to_upper()
	var n := upper.length()
	if n == 0 or trim_end <= 0.001 or trim_start >= 0.999 or trim_start >= trim_end:
		return

	var char_w := char_height * char_width_ratio
	var step := char_w + char_height * spacing_ratio
	var total_w := step * float(n - 1) + char_w
	var start_x := center.x - total_w * 0.5
	var start_y := center.y - char_height * 0.5

	# Count total segments so draw-on / draw-off sweeps evenly across the whole string
	var total_segs := 0
	for i in range(n):
		var ch := upper[i]
		if not GLYPHS.has(ch):
			continue
		for poly: Array in GLYPHS[ch]:
			total_segs += maxi(poly.size() - 1, 0)
	if total_segs == 0:
		return

	var seg_cursor := 0
	var min_seg_f := clampf(trim_start, 0.0, 1.0) * float(total_segs)
	var max_seg_f := clampf(trim_end, 0.0, 1.0) * float(total_segs)
	for i in range(n):
		var ch := upper[i]
		if not GLYPHS.has(ch):
			continue
		var ox := start_x + float(i) * step
		for poly: Array in GLYPHS[ch]:
			for s in range(poly.size() - 1):
				if float(seg_cursor) >= max_seg_f:
					return
				var p0: Array = poly[s]
				var p1: Array = poly[s + 1]
				var a := Vector2(ox + float(p0[0]) * char_w, start_y + float(p0[1]) * char_height)
				var b := Vector2(ox + float(p1[0]) * char_w, start_y + float(p1[1]) * char_height)
				if float(seg_cursor + 1) <= min_seg_f:
					seg_cursor += 1
					continue
				if float(seg_cursor) < min_seg_f:
					# Partially erased segment at the trailing edge
					var cut_t := clampf(min_seg_f - float(seg_cursor), 0.0, 1.0)
					a = a.lerp(b, cut_t)
					r.add_segment_2d(a, b, color, width_mult, 0.0, 0.5, 1.0)
				else:
					var seg_trim := clampf(max_seg_f - float(seg_cursor), 0.0, 1.0)
					r.add_segment_2d(a, b, color, width_mult, 0.0, 0.5, seg_trim)
				seg_cursor += 1

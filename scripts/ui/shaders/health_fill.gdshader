shader_type canvas_item;
render_mode unshaded;

uniform vec4 dark_color : source_color;
uniform vec4 middle_color : source_color;
uniform vec4 bright_color : source_color;
uniform bool low_health = false;

void fragment() {
	float band = floor(UV.y * 3.0);
	vec4 color = band < 1.0 ? bright_color : (band < 2.0 ? middle_color : dark_color);
	if (low_health && mod(floor(TIME * 2.0), 2.0) < 1.0) {
		color = color * 1.15;
	}
	float highlight = step(0.96, UV.y) * 0.12;
	COLOR = vec4(color.rgb + highlight, 1.0);
}

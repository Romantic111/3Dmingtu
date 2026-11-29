shader_type canvas_item;
render_mode unshaded;

uniform vec4 glow_color : source_color;
uniform float strength = 0.9;

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float wave = 0.82 + 0.18 * sin(TIME * 3.0 + UV.y * 17.0 + UV.x * 9.0);
	COLOR = vec4(glow_color.rgb * wave * strength, tex.a * glow_color.a);
}

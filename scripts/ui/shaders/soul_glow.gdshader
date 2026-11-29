shader_type canvas_item;
render_mode unshaded;

uniform vec4 glow_color : source_color;
uniform float strength = 0.65;

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float wave = 0.78 + 0.22 * sin(TIME * 2.2 + UV.x * 13.0);
	COLOR = vec4(glow_color.rgb * wave * strength, tex.a * glow_color.a);
}

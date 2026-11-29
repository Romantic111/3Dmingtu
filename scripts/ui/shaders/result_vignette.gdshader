shader_type canvas_item;
render_mode unshaded;

uniform vec4 shadow_color : source_color;

void fragment() {
	vec2 centered = UV * 2.0 - 1.0;
	float edge = smoothstep(0.35, 1.15, length(centered));
	COLOR = vec4(shadow_color.rgb, edge * shadow_color.a);
}

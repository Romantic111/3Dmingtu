shader_type canvas_item;
render_mode unshaded;

uniform float sweep_progress = 2.0;
uniform vec4 sweep_color : source_color = vec4(0.85, 0.80, 0.70, 0.42);

void fragment() {
	vec2 uv = UV;
	float diagonal = uv.x + uv.y * 0.65;
	float center = sweep_progress * 2.3 - 0.65;
	float band = smoothstep(0.16, 0.0, abs(diagonal - center));
	float edge = step(0.0, sweep_progress) * step(sweep_progress, 1.0);
	COLOR = vec4(sweep_color.rgb, sweep_color.a * band * edge);
}

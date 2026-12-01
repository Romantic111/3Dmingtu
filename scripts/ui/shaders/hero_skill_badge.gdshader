shader_type canvas_item;

uniform sampler2D skill_atlas : source_color, filter_linear, repeat_disable;
uniform sampler2D skill_portrait : source_color, filter_linear, repeat_disable;
uniform bool use_skill_portrait = false;
uniform vec2 cell = vec2(0.0);
uniform bool available = false;
uniform bool highlighted = false;

void fragment() {
	float radius = length(UV - 0.5);
	float aa = max(fwidth(radius), 0.002);
	float outline = 1.0 - smoothstep(0.48 - aa, 0.48 + aa, radius);
	float opening = 1.0 - smoothstep(0.415 - aa, 0.415 + aa, radius);
	vec3 metal = mix(vec3(0.22, 0.11, 0.09), vec3(0.88, 0.67, 0.37), clamp(1.1 - UV.y, 0.0, 1.0));
	if (radius > 0.465 || radius < 0.432) {
		metal *= 0.58;
	}
	vec2 art_uv = mix(vec2(0.08), vec2(0.92), UV);
	vec3 art = use_skill_portrait ? texture(skill_portrait, art_uv).rgb : texture(skill_atlas, (cell + art_uv) * 0.25).rgb;
	vec3 color = mix(metal, art, opening);
	float brightness = highlighted ? 1.30 : (available ? 1.0 : 0.65);
	COLOR = vec4(color * brightness, outline);
}

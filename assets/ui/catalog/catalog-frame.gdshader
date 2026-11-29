shader_type canvas_item;

uniform sampler2D illustration : source_color, filter_linear;
uniform sampler2D artwork_mask : filter_linear, repeat_disable;
uniform sampler2D frame_trim_mask : filter_linear, repeat_disable;
uniform bool trim_frame = false;
uniform bool illustrated = false;
uniform bool emblem = false;
uniform vec4 metal_tint : source_color = vec4(1.0);
uniform float metal_tint_strength = 0.72;
uniform float illustration_aspect = 1.0;
uniform float window_aspect = 1.22;
uniform float vertical_art_alignment = 0.5;
uniform vec4 artwork_bounds = vec4(0.062, 0.073, 0.876, 0.470);
uniform vec4 illustration_uv = vec4(0.0, 0.0, 1.0, 1.0);

void fragment() {
	vec2 p = UV;
	vec4 frame = texture(TEXTURE, p);
	bool gem = abs(p.x - 0.097) / 0.091 + abs(p.y - 0.081) / 0.069 < 1.0;
	bool paper = p.x > 0.066 && p.x < 0.934 && p.y > 0.575 && p.y < 0.943;
	if (!gem && !paper) {
		float brightness = dot(frame.rgb, vec3(0.299, 0.587, 0.114));
		frame.rgb = mix(frame.rgb, min(vec3(1.0), brightness * metal_tint.rgb), metal_tint_strength);
	}
	float aperture = texture(artwork_mask, p).r;
	if (aperture > 0.0) {
		vec2 art_uv = clamp((p - artwork_bounds.xy) / artwork_bounds.zw, vec2(0.0), vec2(1.0));
		if (illustration_aspect > window_aspect) {
			art_uv.x = (art_uv.x - 0.5) * window_aspect / illustration_aspect + 0.5;
		} else {
			float visible_height = illustration_aspect / window_aspect;
			art_uv.y = art_uv.y * visible_height + (1.0 - visible_height) * vertical_art_alignment;
		}
		float light = max(0.0, 1.0 - length((art_uv - vec2(0.5)) * 1.4));
		vec3 painting = vec3(0.09, 0.075, 0.11) + metal_tint.rgb * light * 0.13;
		if (illustrated) {
			if (emblem) {
				vec2 mark_uv = (art_uv - 0.5) * 1.9 + 0.5;
				if (all(greaterThanEqual(mark_uv, vec2(0.0))) && all(lessThanEqual(mark_uv, vec2(1.0)))) {
					vec4 icon = texture(illustration, mark_uv);
					painting = mix(painting, metal_tint.rgb * 0.63, icon.a * 0.72);
				}
			} else {
				vec4 art = texture(illustration, illustration_uv.xy + art_uv * illustration_uv.zw);
				painting = mix(painting, art.rgb, art.a);
			}
		}
		frame = mix(frame, vec4(painting, 1.0), aperture);
	}
	if (trim_frame) {
		frame.a *= texture(frame_trim_mask, p).r;
	}
	COLOR = frame;
}

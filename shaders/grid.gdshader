shader_type spatial;
// Simple world-space grid so movement speed and scale are easy to read.

uniform vec4 base_color : source_color = vec4(0.55, 0.58, 0.62, 1.0);
uniform vec4 line_color : source_color = vec4(0.25, 0.27, 0.30, 1.0);
uniform float cell_size = 1.0;
uniform float line_width = 0.03;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// Project the grid along the dominant axis of the surface normal.
	vec3 n = abs(world_normal);
	vec2 uv = n.y >= n.x && n.y >= n.z ? world_pos.xz : (n.x >= n.z ? world_pos.zy : world_pos.xy);
	vec2 cell = abs(fract(uv / cell_size - 0.5) - 0.5) * cell_size;
	// Anti-aliased line: fade out as the grid gets smaller than a pixel.
	float aa = max(fwidth(uv.x), fwidth(uv.y));
	float d = min(cell.x, cell.y);
	float line = (1.0 - smoothstep(line_width, line_width + aa, d)) * (1.0 - smoothstep(0.3, 1.0, aa / cell_size));
	ALBEDO = mix(base_color.rgb, line_color.rgb, line);
	ROUGHNESS = 0.9;
}

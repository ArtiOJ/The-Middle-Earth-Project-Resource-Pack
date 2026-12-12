#ifndef TMEP_REGION_ELVEN_GLSL
#define TMEP_REGION_ELVEN_GLSL

// Look GRADE_ELVEN: the elven refuges, the "pretty" places. See include/regions.glsl for what each hook is for.
//
//   variant 0, Rivendell: a hidden valley held in a late afternoon that never quite ends. Amber and honey light,
//       soft contrast with warm lifted shadows, greens leaning toward autumn gold, a warm glow low around the sky on
//       the sun's side, and a soft luminous mist lying in the valley bottom that catches the light. At night the
//       mist and the distance keep a dim lamplit amber.
//   variant 1, the Grey Havens: silver, grey and sea-blue. Colour drains toward pearl, sea mist drifts in low off the
//       water (eastward, from the sea), and the western horizon (-X) glows faintly, as if the light of the West shows
//       through: pearl-white by day, gold toward evening, lingering silver into the night.
//
// Datapack knobs: `extra` sets the height of the mist floor (y = 50 + extra * 150; 0.1 is sea level), `wind` how fast
// the mist drifts in. Both arrive faded with amount, so they are un-faded here (presets use amount 1).

const vec3 ELVEN_LUMA = vec3(0.2126, 0.7152, 0.0722);

float elven_variant(RegionLook look) {
    return clamp(look.variant, 0.0, 1.0);
}

/** 1 looking due west (-X), falling to 0 looking north or south and staying 0 to the east. */
float elven_west(vec3 direction) {
    vec2 level = direction.xz / max(length(direction.xz), 1e-4);
    return max(-level.x, 0.0);
}

/** Late afternoon into dusk: the sun low in the west (or just set there); fades toward midnight. */
float elven_evening(vec3 sun) {
    return smoothstep(0.25, 0.9, -sun.x) * (1.0 - smoothstep(0.35, 0.75, sun.y));
}

/** The light of the West on the horizon, linear. Pearl by day, gold at sunset, a faint silver left at night. */
vec3 elven_west_light(vec3 direction, vec3 sun) {
    float west = elven_west(direction);
    if (west <= 0.0) {
        return vec3(0.0);
    }
    float day = smoothstep(-0.12, 0.1, sun.y);
    float evening = elven_evening(sun);
    float up = max(direction.y, 0.0);
    float band = exp(-up * 6.0) * smoothstep(-0.06, 0.02, direction.y);
    float lobe = pow(west, 3.0) + 0.2 * west;
    // faint rays fanning up out of the western horizon, fixed in the sky, breathing very slowly
    vec2 level = direction.xz / max(length(direction.xz), 1e-4);
    float azimuth = atan(level.y, -level.x);
    float rays = atmos_noise(vec2(azimuth * 11.0, 2.7)) * 0.6 + atmos_noise(vec2(azimuth * 27.0, 8.3)) * 0.4;
    float breathe = 0.85 + 0.15 * sin(GameTime * 1200.0 * 0.021);
    float rayBand = exp(-up * 2.2) * smoothstep(-0.02, 0.04, direction.y) * pow(west, 6.0);
    float shape = band * lobe + rayBand * smoothstep(0.35, 0.85, rays) * 0.45 * breathe;
    float strength = mix(0.035 + 0.12 * evening, mix(0.12, 0.75, evening), day);
    vec3 pearl = mix(vec3(0.74, 0.84, 1.0), vec3(0.95, 0.92, 0.84), day);
    vec3 tint = mix(pearl, vec3(1.0, 0.78, 0.5), evening * day);
    return tint * shape * strength;
}

/** Height mist along a view ray: optical depth through a layer thinning exponentially above `floorY`. */
float elven_mist_depth(float h0, float h1, float len, float floorY, float scale) {
    float a = exp(-max(h0 - floorY, 0.0) / scale);
    float b = exp(-max(h1 - floorY, 0.0) / scale);
    float dh = max(h1, floorY) - max(h0, floorY);
    if (abs(dh) < 0.05) {
        return len * 0.5 * (a + b);
    }
    return len * scale * (a - b) / dh;
}

vec3 elven_rivendell_grade(vec3 color) {
    // autumn in the valley: greens lean toward olive and gold
    float green = max(color.g - max(color.r, color.b), 0.0);
    vec3 c = color + vec3(0.42, 0.0, -0.08) * green;
    // soft contrast; shadows lifted to a warm brown so the valley is never black
    c = c * 0.9 + vec3(0.04, 0.026, 0.012);
    // amber evening light: more orange than Lothlorien's gold, and a touch less saturated
    c *= vec3(1.08, 0.98, 0.82);
    float luma = dot(c, ELVEN_LUMA);
    c = mix(vec3(luma), c, 0.94);
    // highlights glow honey
    c += vec3(1.0, 0.72, 0.38) * smoothstep(0.45, 1.0, luma) * 0.07;
    // the dark keeps a lamplit warmth
    c *= mix(vec3(1.0), vec3(1.06, 0.98, 0.86), 1.0 - smoothstep(0.03, 0.2, luma));
    return c;
}

vec3 elven_havens_grade(vec3 color) {
    float luma = dot(color, ELVEN_LUMA);
    // colour drains toward silver; the sea and sky keep a little of their blue
    float sea = smoothstep(0.0, 0.25, color.b - color.r);
    vec3 c = mix(vec3(luma), color, mix(0.66, 0.85, sea));
    c *= vec3(0.95, 0.99, 1.05);
    // soft contrast, shadows lifted to a cool slate: moonlit nights stay readable
    c = c * 0.91 + vec3(0.026, 0.032, 0.042);
    // highlights turn pearl
    float bright = dot(c, ELVEN_LUMA);
    c = mix(c, vec3(bright) * vec3(0.98, 1.0, 1.03), smoothstep(0.55, 1.0, bright) * 0.35);
    c += vec3(0.9, 0.95, 1.0) * smoothstep(0.6, 1.0, bright) * 0.04;
    return c;
}

vec3 elven_grade(RegionLook look, vec3 color) {
    float v = elven_variant(look);
    return mix(elven_rivendell_grade(color), elven_havens_grade(color), v);
}

void elven_sky_state(RegionLook look, inout LightState state) {
    // fair-weather places: the overcast thins and storms soften (the world's rain still falls)
    float v = elven_variant(look);
    state.rain *= 1.0 - look.amount * mix(0.35, 0.1, v);
    atmosStorm *= 1.0 - look.amount * mix(0.6, 0.3, v);
}

vec3 elven_sky(RegionLook look, vec3 background, RegionPixel px, vec3 sun) {
    float v = elven_variant(look);
    vec3 direction = px.direction;
    float day = smoothstep(-0.12, 0.1, sun.y);
    float up = max(direction.y, 0.0);
    float band = exp(-up * 4.5) * smoothstep(-0.1, 0.02, direction.y);
    float facing = dot(direction, sun);
    float luma = dot(background, ELVEN_LUMA);

    // Rivendell: the dome softened warm, a golden band around the horizon heaviest on the sun's side, a wide amber
    // aureole around the sun; at night lamplight from the valley faintly on the low haze
    vec3 riv = mix(background, background * vec3(1.12, 1.0, 0.8), 0.6);
    float sunSide = pow(max(facing, 0.0) * 0.5 + 0.5, 3.0);
    riv += vec3(1.0, 0.62, 0.26) * band * (0.07 + 0.3 * sunSide) * day;
    float angle = acos(clamp(facing, -1.0, 1.0));
    riv += vec3(1.0, 0.7, 0.35) * exp(-angle * 2.2) * 0.22 * day * smoothstep(-0.05, 0.1, sun.y);
    riv += vec3(0.022, 0.013, 0.005) * band * (1.0 - day);

    // the Havens: a paler, silvered sky with the light of the West on its horizon; moonlit nights stay silver
    vec3 hav = mix(background, vec3(luma) * vec3(0.86, 0.96, 1.12), 0.3);
    hav += elven_west_light(direction, sun);
    hav += vec3(0.0016, 0.0024, 0.0036) * (1.0 - day) * smoothstep(-0.1, 0.2, direction.y);

    return mix(background, mix(riv, hav, v), look.amount);
}

vec3 elven_cloud(RegionLook look, vec3 cloudColor, RegionPixel px) {
    float v = elven_variant(look);
    float luma = dot(cloudColor, ELVEN_LUMA);
    // honeyed clouds over the valley
    vec3 riv = cloudColor * vec3(1.07, 0.95, 0.8) + vec3(0.03, 0.015, 0.0) * luma;
    // silvered clouds over the sea, the low western ones touched with pale gold
    float west = elven_west(px.direction);
    float low = exp(-max(px.direction.y, 0.0) * 5.0);
    vec3 hav = mix(cloudColor, vec3(luma) * vec3(0.94, 0.98, 1.05), 0.45);
    hav *= 1.0 + vec3(0.16, 0.12, 0.06) * west * west * low;
    return mix(cloudColor, mix(riv, hav, v), look.amount);
}

void elven_fog(RegionLook look, inout vec3 fogColor, inout float light, RegionPixel px, LightState state) {
    float v = elven_variant(look);
    vec3 sun = state.sun;
    float day = smoothstep(-0.1, 0.15, sun.y);
    float facing = max(dot(px.direction, sun), 0.0);
    // Rivendell: the valley air glows toward the sun; at night it keeps a dim lamplit amber
    vec3 rivColor = mix(vec3(0.55, 0.38, 0.22), fogColor * vec3(1.04, 0.98, 0.9), day);
    float rivLight = max(light * (1.0 + 0.7 * pow(facing, 4.0) * day), 0.14);
    // the Havens: silver sea air, moonlit at night, lit pale gold from the west toward evening
    float west = elven_west(px.direction);
    float evening = elven_evening(sun);
    vec3 havColor = mix(vec3(0.52, 0.6, 0.74), fogColor, day);
    havColor = mix(havColor, vec3(0.95, 0.84, 0.68), west * west * evening * day * 0.5);
    float havLight = max(light * (1.0 + 0.5 * west * west * evening), 0.13);
    fogColor = mix(fogColor, mix(rivColor, havColor, v), look.amount);
    light = mix(light, mix(rivLight, havLight, v), look.amount);
}

vec3 elven_haze(RegionLook look, vec3 color, RegionPixel px, LightState state, vec3 sun) {
    float strength = look.amount * smoothstep(0.05, 0.5, px.skyExposure);
    if (strength < 0.01) {
        return color;
    }
    float v = elven_variant(look);
    float extra = clamp(look.extra / max(look.amount, 0.05), 0.0, 1.0);
    float wind = clamp(look.wind / max(look.amount, 0.05), 0.0, 1.0);

    // a mist layer lying on the valley floor (Rivendell) or the sea (the Havens), anchored in the world
    float floorY = 50.0 + extra * 150.0;
    float scale = mix(9.0, 12.0, v);
    float len = px.surface ? px.distance : 900.0;
    float h0 = px.origin.y;
    float h1 = h0 + px.direction.y * len;
    float depth = elven_mist_depth(h0, h1, len, floorY, scale) * mix(0.007, 0.014, v);
    if (depth < 0.002) {
        return color;
    }

    // breaks and banks in the mist, drifting east off the sea: two phases crossfaded so the drift loops cleanly
    vec2 at = (px.origin.xz + px.direction.xz * min(len, 220.0)) / 38.0;
    float speed = mix(0.15, 1.2, wind) * mix(0.4, 1.0, v);
    float cycle = fract(px.seconds / 300.0);
    vec2 drift = vec2(1.0, 0.25) * speed * 300.0 / 38.0;
    float n1 = atmos_noise(at - drift * cycle);
    float n2 = atmos_noise(at - drift * fract(cycle + 0.5) + vec2(13.7, 4.1));
    float banks = mix(n1, n2, abs(cycle * 2.0 - 1.0));
    float detail = atmos_noise(at * 3.4 + vec2(5.3, 1.7));
    depth *= mix(0.45, 1.4, smoothstep(0.25, 0.8, banks * 0.7 + detail * 0.3));

    // its colour: what light it catches
    float day = smoothstep(-0.1, 0.15, sun.y);
    float golden = smoothstep(-0.1, 0.05, sun.y) * (1.0 - smoothstep(0.1, 0.4, sun.y));
    float toward = pow(max(dot(px.direction, sun), 0.0), 5.0);
    float moonward = pow(max(dot(px.direction, -sun), 0.0), 6.0);
    vec3 rivDay = mix(vec3(1.0, 0.86, 0.64) * 0.82, vec3(1.0, 0.72, 0.45) * 0.78, golden);
    vec3 riv = mix(vec3(0.17, 0.12, 0.075), rivDay * (0.75 + 0.6 * toward), day);
    float west = elven_west(px.direction);
    float evening = elven_evening(sun);
    vec3 havDay = mix(vec3(0.84, 0.88, 0.92) * 0.85, vec3(0.92, 0.84, 0.74) * 0.8, golden);
    vec3 hav = mix(vec3(0.16, 0.19, 0.25) * (1.0 + 0.5 * moonward), havDay * (0.8 + 0.4 * toward), day);
    hav += vec3(0.22, 0.18, 0.11) * west * west * evening * mix(0.4, 1.0, day);
    vec3 mist = mix(riv, hav, v);
    float mistLuma = dot(mist, ELVEN_LUMA);
    mist = mix(mist, vec3(mistLuma) * 0.85, state.rain * 0.5);

    float alpha = (1.0 - exp(-depth)) * mix(0.5, 0.65, v) * strength;
    return mix(color, mist, alpha);
}

#endif

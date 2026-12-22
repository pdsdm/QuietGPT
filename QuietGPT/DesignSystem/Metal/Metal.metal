#include <metal_stdlib>
using namespace metal;

namespace quiet {

static float hash(float2 p) {
    return fract(sin(dot(p, float2(12.9898, 78.233))) * 43758.5453);
}

static float box(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

static float smax(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (a - b) / k, 0.0, 1.0);
    return mix(b, a, h) + k * h * (1.0 - h);
}

static float seg(float2 p, float x0, float x1) {
    return length(float2(p.x - clamp(p.x, min(x0, x1), max(x0, x1)), p.y));
}

static float bands(float h, float3 r) {
    float v = 0.045 + 0.52 * (1.0 - smoothstep(-0.68, 0.02, h));
    v += 0.45 * exp(-16.0 * (h + 0.33) * (h + 0.33)) + 0.9 * exp(-90.0 * (h - 0.48) * (h - 0.48)) + 0.37 * exp(-22.0 * (h - 0.74) * (h - 0.74));
    v *= 0.29 + 0.71 * smoothstep(-0.96, 0.14, r.z);
    v += 0.73 * pow(clamp(-0.85 * r.x - 0.46 * r.z, 0.0, 1.0), 7.0) + 0.85 * pow(clamp(0.91 * r.x - 0.39 * r.z, 0.0, 1.0), 13.0);
    return v;
}

struct Bar {
    float2 size;
    float time;
    float light;
    int kind;
    float4 a;
    float3 b;
    float4 m;
};

static float barField(Bar s, float2 px) {
    float2 p = (px - 0.5 * s.size) / (s.size.y * 0.5);
    float W = s.size.x / s.size.y;
    if (s.kind == 2) {
        float d = seg(p, -(W - s.a.z), W - s.a.z);
        return (s.a.y * s.a.y - d * d) * 0.62;
    }
    if (s.kind == 3) {
        float hl = s.a.z;
        float h = mix(-W + 1.0 + hl, W - 1.0 - hl, s.a.x);
        float d = seg(p, mix(h - hl, -W + 1.0, s.b.x), h + hl);
        float k = s.b.z;
        if (s.b.y > 0.0) {
            float u = clamp((p.x - h) / (hl + k), -1.0, 1.0);
            k -= s.b.y * 0.30 * (1.0 - u * u);
        }
        return (k * k - d * d) * 0.8;
    }
    float d = seg(p, -(W - 1.0), mix(-(W - 1.0), W - 1.0, s.a.x));
    return 0.86 * 0.86 - d * d;
}

static float3 liquid(Bar s, float2 p, float W, float3 n) {
    float2 w = float2(0.0);
    int e = int(s.m.x + 0.5);
    float K = s.m.y;
    if (e == 1) {
        float2 d = p - float2(s.m.w, 0.0);
        float l = length(d);
        float f = l - K * (W + abs(s.m.w) + 2.0);
        w = d / max(l, 0.05) * sin(f * 6.0) * exp(-f * f * 0.9) * 1.5 * (1.0 - K * 0.6);
    } else if (e == 12) {
        w = s.m.w * float2(sin(p.x * 3.1 - K) * 1.05 + sin(p.y * 2.6 + p.x * 1.3 - K * 0.7) * 0.5, cos(p.x * 2.3 - K * 1.2) * 0.75);
    } else if (e == 11) {
        float g = K * 12.566;
        w = float2(cos(p.x * 2.2 - g) * 0.8, sin(p.x * 2.2 - g) * 0.5) * smoothstep(0.0, 0.06, K) * (1.0 - smoothstep(0.94, 1.0, K));
    }
    return normalize(n + float3(w * smoothstep(0.05, 0.6, n.z), 0.0));
}

static float3 relief(float2 g, float s) {
    return normalize(float3(-0.5 * g, sqrt(max(s, 0.0)) + 0.0008));
}

static float finish(float3 n, float time, float sway, float extra) {
    float3 r = reflect(float3(0.0, 0.0, -1.0), n);
    r.y = -r.y;
    float h = r.y + 0.26 * r.x + sway * sin(4.0 * r.x + r.z + time * 0.8) + extra;
    return bands(h, r);
}

static float2 barShade(Bar s, float2 px) {
    float u = s.size.y * 0.5;
    float f = barField(s, px);
    if (f < -0.25) return float2(0.0);
    float e = 1.2;
    float2 g = float2(barField(s, px + float2(e, 0)) - barField(s, px - float2(e, 0)), barField(s, px + float2(0, e)) - barField(s, px - float2(0, e))) / (2.0 * e / u);
    float d = -f / max(length(g), 0.02) * u;
    float alpha = clamp(0.5 - d, 0.0, 1.0) * smoothstep(-0.06, -0.02, f);
    if (alpha <= 0.0) return float2(0.0);
    float3 n = relief(g, f);
    float2 p = (px - 0.5 * s.size) / u;
    float2 q = p * 1.25;
    if (s.kind == 3) q.x -= s.a.x * 3.0;
    q += 0.7 * sin(q.yx * 1.4 + s.time * float2(0.9, 0.7));
    q += 0.4 * sin(q.yx * 2.3 - s.time * float2(0.7, 1.1));
    float amount = s.kind == 2 ? 0.03 : s.kind == 3 ? 0.10 : 0.12;
    n = normalize(n + float3(sin(q.x * 1.5 + q.y), cos(q.y * 1.7 - q.x * 0.6), 0.0) * 0.34 * smoothstep(0.2, 0.9, n.z) * amount);
    if (s.m.x > 0.5) {
        float W = s.size.x / s.size.y;
        float2 lp = p;
        if (s.kind == 3) {
            lp.x -= mix(-W + 1.0 + s.a.z, W - 1.0 - s.a.z, s.a.x);
            if (s.b.x < 0.01) W = s.a.z + 0.76;
        }
        n = liquid(s, lp, W, n);
    }
    float sway = s.kind == 2 ? 0.012 : s.kind == 3 ? 0.03 : 0.05;
    float extra = s.kind == 2 ? 0.05 * sin(p.x * 0.55 - s.time * 0.5) : 0.0;
    float v = finish(n, s.time, sway, extra);
    if (s.kind == 3) v = mix(v, 0.42 + 0.58 * v, s.a.w);
    if (s.kind == 2) v *= mix(1.0, 0.38, exp(-0.55 * p.x * p.x));
    v = mix(v, mix(0.99, 0.16, s.light), pow(clamp(1.0 - n.z, 0.0, 1.0), 3.5));
    return float2(clamp(v, 0.0, 1.0), alpha);
}

static float ext(float d, float z, float h, float r) {
    float2 w = float2(d + r, abs(z) - h + r);
    return min(max(w.x, w.y), 0.0) + length(max(w, 0.0)) - r;
}

struct Lock {
    float2 rot;
    float2 open;
    int shape;
    float time;
    float light;
    float flash;
    float fine;
};

static float3 inverse(Lock s, float3 p) {
    float a = cos(s.rot.y), b = sin(s.rot.y);
    p = float3(p.x, a * p.y + b * p.z, -b * p.y + a * p.z);
    a = cos(s.rot.x);
    b = sin(s.rot.x);
    return float3(a * p.x - b * p.z, p.y, b * p.x + a * p.z);
}

static float3 forward(Lock s, float3 p) {
    float a = cos(s.rot.x), b = sin(s.rot.x);
    p = float3(a * p.x + b * p.z, p.y, -b * p.x + a * p.z);
    a = cos(s.rot.y);
    b = sin(s.rot.y);
    return float3(p.x, a * p.y - b * p.z, b * p.y + a * p.z);
}

static float3 shackle(Lock s, float3 p) {
    p.y -= 0.34 + s.open.x;
    p.x += 0.47;
    float a = cos(s.open.y), b = sin(s.open.y);
    p = float3(a * p.x - b * p.z, p.y, b * p.x + a * p.z);
    p.x -= 0.47;
    return p;
}

static float solid(Lock s, float3 p) {
    if (s.shape == 0) {
        float3 w = p + 0.022 * sin(p.yzx * 2.7 + float3(0.4, 1.9, 3.1)) + 0.008 * sin(p.zxy * 5.9 + float3(2.2, 0.3, 1.1));
        float b = ext(box(w.xy - float2(0.01, -0.43), float2(0.83, 0.61), 0.28), w.z, 0.36, 0.17);
        float k = -smax(0.135 - length(w.xy - float2(0.0, -0.33)), -box(w.xy - float2(0.006, -0.53), float2(0.068, 0.20), 0.06), 0.05);
        b = smax(b, -smax(k, 0.08 - p.z, 0.03), 0.05);
        float3 q = shackle(s, p);
        q += 0.015 * sin(q.yzx * 3.3 + float3(1.3, 0.2, 2.4));
        float c = q.y > 0.0 ? length(float2(length(q.xy) - 0.47, q.z)) : length(float3(abs(q.x) - 0.47, min(q.y + (q.x < 0.0 ? 1.0 : 0.42), 0.0), q.z));
        c -= 0.148 + 0.008 * sin(q.x * 4.1 + q.y * 3.3 + 0.7);
        return -smax(-b, -c, 0.028);
    }
    float2 g = p.xy / 0.37;
    float l = s.open.x / 0.37;
    float b = max(box(g - float2(0.0, -1.0), float2(2.5, 1.5), 0.05), -box(g - float2(0.0, -1.0), float2(0.5), 0.05));
    float c = min(box(g - float2(0.0, 2.0 + l), float2(1.54, 0.5), 0.05), min(box(g - float2(2.0, 0.7 + l), float2(0.5, 0.8), 0.05), box(g - float2(-2.0, 0.5 + l * 0.5), float2(0.5, 1.0 + l * 0.5), 0.05)));
    return ext(min(b, c) * 0.37, p.z, 0.34, 0.045);
}

struct Hit {
    float3 p;
    float3 n;
    float alpha;
};

static Hit cast(Lock s, float2 px, float2 size) {
    Hit hit = {float3(0.0), float3(0.0, 0.0, 1.0), 0.0};
    float u = min(size.x, size.y) / 2.9;
    float2 q = (px - 0.5 * size) / u + float2(0.0, 0.12);
    if (dot(q, q) > 4.4) return hit;
    float3 a = inverse(s, float3(q, 2.6));
    float3 d = inverse(s, float3(0.0, 0.0, -1.0));
    float k = 0.6, best = 9.0, at = 0.0, e = 1.1 / u;
    float stride = s.shape == 0 ? 0.76 : 0.92;
    for (int i = 0; i < 72; i++) {
        float m = solid(s, a + d * k);
        if (m < best) {
            best = m;
            at = k;
        }
        if (m < 0.0014 || k > 4.6) break;
        k += m * stride;
    }
    if (best > e) return hit;
    hit.alpha = best < 0.004 ? 1.0 : 1.0 - best / e;
    hit.p = a + d * at;
    float2 h = float2(1.0, -1.0) * 0.0035;
    hit.n = normalize(h.xyy * solid(s, hit.p + h.xyy) + h.yyx * solid(s, hit.p + h.yyx) + h.yxy * solid(s, hit.p + h.yxy) + h.xxx * solid(s, hit.p + h.xxx));
    return hit;
}

static float shadow(Lock s, float3 p, float3 n) {
    return clamp(0.35 + 0.65 * solid(s, p + n * 0.16) / 0.16, 0.0, 1.0);
}

static float chrome(Lock s, float3 p, float3 n) {
    float3 w = forward(s, n);
    float3 q = p * 1.9;
    q += 0.75 * sin(q.yzx * 1.3 + s.time * float3(0.62, 0.5, 0.71));
    q += 0.42 * sin(q.zxy * 2.1 - s.time * float3(0.8, 0.66, 0.57));
    float3 f = float3(sin(q.x * 1.5 + q.y), cos(q.y * 1.7 - q.x * 0.6), 0.0);
    float3 m = normalize(w + f * mix(0.10, 0.33, smoothstep(0.2, 1.0, w.z)) * s.fine);
    float3 r = reflect(float3(0.0, 0.0, -1.0), m);
    r.y = -r.y;
    float v = bands(r.y + 0.26 * r.x + 0.12 * sin(4.0 * r.x + r.z + s.time * 0.8), r) * mix(0.35, 1.0, shadow(s, p, n));
    v += s.flash * exp(-pow((p.y + p.x * 0.4 + 1.6 - s.flash * 3.4) * 3.0, 2.0));
    return clamp(mix(v, mix(0.99, 0.16, s.light), pow(clamp(1.0 - w.z, 0.0, 1.0), 3.5)), 0.0, 1.0);
}

static float lit(Lock s, float3 p, float3 n) {
    float3 w = forward(s, n);
    float3 l = normalize(float3(-0.62 + 0.25 * sin(s.time * 0.6), 0.72, 0.62));
    float f = max(dot(w, l), 0.0);
    float k = pow(max(dot(normalize(l + float3(0.0, 0.0, 1.0)), w), 0.0), 14.0);
    return (0.05 + 0.62 * f + 0.55 * k + 0.35 * pow(1.0 - max(w.z, 0.0), 2.0) * smoothstep(-0.3, 0.6, w.x)) * mix(0.3, 1.0, shadow(s, p, n));
}

static float keyhole(float3 p) {
    if (p.z <= 0.0) return 0.0;
    return 1.0 - smoothstep(0.0, 0.02, min(length(p.xy - float2(0.0, -0.33)) - 0.135, box(p.xy - float2(0.0, -0.53), float2(0.068, 0.18), 0.03)));
}

static float glyph(texture2d<half> atlas, float index, float2 f) {
    constexpr sampler smooth(coord::normalized, address::clamp_to_edge, filter::linear);
    return atlas.sample(smooth, float2((index + clamp(f.x, 0.02, 0.98)) / 15.0, f.y)).a;
}

static float sea(float2 q, float t) {
    q += 0.55 * sin(q.yx * 0.95 + t * float2(0.27, 0.21));
    q += 0.22 * sin(q.yx * 1.7 - t * float2(0.17, 0.23) + 1.7);
    return sin(q.x * 1.15 + q.y * 0.8) + 0.5 * sin(q.y * 1.45 - q.x * 0.6 + t * 0.19);
}

static float letters(device const half *map, int2 grid, float2 uv) {
    float2 c = clamp(uv, 0.004, 0.996) * float2(grid) - 0.5;
    int2 i = int2(floor(c));
    float2 f = c - float2(i);
    int2 lo = clamp(i, int2(0), grid - 1);
    int2 hi = clamp(i + 1, int2(0), grid - 1);
    float a = mix(float(map[lo.y * grid.x + lo.x]), float(map[lo.y * grid.x + hi.x]), f.x);
    float b = mix(float(map[hi.y * grid.x + lo.x]), float(map[hi.y * grid.x + hi.x]), f.x);
    return mix(a, b, f.y);
}

}

[[ stitchable ]] half4 metalBar(float2 position, half4 color, float2 size, float time, float light, float kind, float4 a, float3 b, float4 m) {
    quiet::Bar s = {size, time, light, int(kind + 0.5), a, b, m};
    float2 v = quiet::barShade(s, float2(position.x, size.y - position.y));
    return half4(half3(v.x), 1.0) * v.y * color.a;
}

[[ stitchable ]] half4 metalLock(float2 position, half4 color, float2 size, float time, float light, float shape, float2 rot, float2 open, float flash) {
    quiet::Lock s = {rot, open, int(shape + 0.5), time, light, flash, size.x < 70.0 ? 0.22 : shape < 0.5 ? 0.68 : 1.0};
    quiet::Hit hit = quiet::cast(s, float2(position.x, size.y - position.y), size);
    if (hit.alpha <= 0.0) return half4(0.0);
    return half4(half3(quiet::chrome(s, hit.p, hit.n)), 1.0) * hit.alpha * color.a;
}

[[ stitchable ]] half4 asciiLock(float2 position, half4 color, float2 size, float time, float light, float2 cell, float2 rot, float2 open, float flash, texture2d<half> atlas) {
    quiet::Lock s = {rot, open, 0, time, light, flash, 0.68};
    float2 id = floor(position / cell);
    float2 c = (id + 0.5) * cell;
    quiet::Hit hit = quiet::cast(s, float2(c.x, size.y - c.y), size);
    if (hit.alpha <= 0.0 || quiet::keyhole(hit.p) > 0.5) return half4(0.0);
    float v = 0.04 + quiet::lit(s, hit.p, hit.n) * 1.2 + 0.75 * smoothstep(0.45, 1.0, quiet::chrome(s, hit.p, hit.n));
    v = clamp(v, 0.0, 1.0);
    float d = light > 0.5 ? 1.0 - v * 0.86 : v;
    float index = 1.0 + floor(clamp(pow(d, 0.8) * 1.08, 0.0, 1.0) * 9.99);
    float alpha = 0.34 + 0.66 * d;
    float3 w = quiet::forward(s, hit.n);
    if (w.z < 0.24) {
        float angle = fmod(atan2(w.y, w.x) + 6.2832, 3.14159) / 3.14159 * 4.0;
        index = 11.0 + fmod(floor(angle + 0.5), 4.0);
        alpha = 0.9;
    }
    float k = min(1.0, quiet::glyph(atlas, index, (position - id * cell) / cell) * alpha * 1.25);
    return color * k;
}

[[ stitchable ]] half4 metalSea(float2 position, half4 color, float2 size, float time, float light, float amount, float edge) {
    float2 px = float2(position.x, size.y - position.y);
    float2 q = (px - 0.5 * size) / size.x * 2.05;
    float e = 0.012;
    float s0 = quiet::sea(q, time);
    float3 n = normalize(float3(s0 - quiet::sea(q + float2(e, 0), time), s0 - quiet::sea(q + float2(0, e), time), e * 3.1));
    float3 r = reflect(float3(0.0, 0.0, -1.0), n);
    float h = r.y + 0.35 * r.x;
    float y = position.y / size.y;
    float f = 0.10 + 0.78 * exp(-15.0 * (h - 0.40) * (h - 0.40)) * (0.55 + 0.45 * smoothstep(-0.9, 0.6, r.x)) + 0.42 * (1.0 - smoothstep(-0.80, -0.05, h)) + 0.35 * exp(-70.0 * (h + 0.30) * (h + 0.30));
    float room = mix(1.0, 0.34, smoothstep(edge - 0.10, edge + 0.06, y));
    float k = clamp(f, 0.0, 1.0) * amount * room * smoothstep(0.0, 0.10, y) * (1.0 - smoothstep(0.88, 1.0, y));
    k = max(k + (quiet::hash(position) - 0.5) / 255.0, 0.0);
    return half4(half3(light > 0.5 ? 0.04 : 1.0) * k, k) * color.a;
}

[[ stitchable ]] half4 metalSoft(float2 position, half4 color, float light) {
    if (color.a <= 0.0) return color;
    half3 v = color.rgb / color.a;
    v = light > 0.5 ? ((v - 0.5h) * 0.45h + 0.5h) * 1.5h : ((v - 0.5h) * 0.5h + 0.5h) * 0.8h;
    half a = color.a * 0.55h;
    return half4(clamp(v, 0.0h, 1.0h) * a, a);
}

[[ stitchable ]] half4 metalInk(float2 position, half4 color, float2 origin, float width, float time, float light, float fold, half4 tint, half4 base) {
    float2 px = position + origin;
    float2 q = float2(px.x, -px.y) / max(width, 1.0) * (2.05 + fold);
    float e = 0.012;
    float s0 = quiet::sea(q, time);
    float3 n = normalize(float3(s0 - quiet::sea(q + float2(e, 0), time), s0 - quiet::sea(q + float2(0, e), time), e * 3.1));
    float3 r = reflect(float3(0.0, 0.0, -1.0), n);
    float h = r.y + 0.35 * r.x;
    float f = 0.10 + 0.78 * exp(-15.0 * (h - 0.40) * (h - 0.40)) * (0.55 + 0.45 * smoothstep(-0.9, 0.6, r.x)) + 0.42 * (1.0 - smoothstep(-0.80, -0.05, h)) + 0.35 * exp(-70.0 * (h + 0.30) * (h + 0.30));
    half k = half(clamp(f, 0.0, 1.0) * (light > 0.5 ? 0.62 : 0.78));
    return half4(mix(base.rgb, tint.rgb, k), 1.0h) * color.a;
}

[[ stitchable ]] half4 metalTitle(float2 position, half4 color, float2 size, float time, float light, float2 grid, device const void *data, int bytes) {
    device const half *map = (device const half *)data;
    int2 cells = int2(grid);
    float2 px = float2(position.x, position.y);
    float s = quiet::letters(map, cells, px / size);
    if (s < -0.25) return half4(0.0);
    float u = size.y * 0.5;
    float e = 1.0;
    float2 g = float2(quiet::letters(map, cells, (px + float2(e, 0)) / size) - quiet::letters(map, cells, (px - float2(e, 0)) / size), quiet::letters(map, cells, (px - float2(0, e)) / size) - quiet::letters(map, cells, (px + float2(0, e)) / size)) / (2.0 * e / u);
    float d = -s / max(length(g), 0.02) * u;
    float alpha = clamp(0.5 - d * 1.5, 0.0, 1.0) * smoothstep(-0.06, -0.02, s);
    if (alpha <= 0.0) return half4(0.0);
    float3 n = quiet::relief(g, s);
    float2 p = float2(px.x - 0.5 * size.x, 0.5 * size.y - px.y) / u;
    float2 q = p * 1.05;
    q += 0.7 * sin(q.yx * 1.4 + time * float2(0.9, 0.7));
    q += 0.4 * sin(q.yx * 2.3 - time * float2(0.7, 1.1));
    n = normalize(n + float3(sin(q.x * 1.5 + q.y), cos(q.y * 1.7 - q.x * 0.6), 0.0) * 0.34 * smoothstep(0.2, 0.9, n.z) * 0.62);
    float v = quiet::finish(n, time, 0.07, 0.0);
    v = mix(v, mix(0.99, 0.16, light), pow(clamp(1.0 - n.z, 0.0, 1.0), 3.5));
    return half4(half3(clamp(v, 0.0, 1.0)), 1.0) * alpha * color.a;
}

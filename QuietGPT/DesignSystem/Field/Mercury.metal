#include <metal_stdlib>
using namespace metal;

// Orthographic height field. Warping the disk before lifting it to a
// hemisphere gives a smooth, moving silhouette without a ray-marching loop.
static float heightAt(float2 p, float t, float2 touch, thread float &edge) {
    float2 q = p + .105 * sin(p.yx * 3.9 + float2(t, -t * .82))
                 + .053 * sin(float2(p.x + p.y, p.x - p.y) * 4.3 + .73 * t);
    edge = 1.0 - dot(q, q);
    float2 delta = p - touch;
    float ripple = .18 * exp(-4.0 * dot(delta, delta));
    float fold = sin(4.0 * p.x + 2.8 * p.y + t) * cos(3.2*p.y - .76*t);
    return sqrt(max(edge, 0.0)) * (.96 + .16 * fold + ripple);
}

[[ stitchable ]] half4 mercury(float2 position, half4 input, float2 size, float time, float2 touch, float light) {
    float scale = min(size.x, size.y) * .395;
    float2 p = (position - .5 * size) / scale;
    float edge, unused;
    float t = time * .64;
    float z = heightAt(p, t, touch, edge);
    if (edge < 0) return half4(0);
    float e = .002;
    float dx = z - heightAt(p + float2(e,0), t, touch, unused);
    float dy = z - heightAt(p + float2(0,e), t, touch, unused);
    float3 n = normalize(float3(dx,dy,e));
    float3 r = reflect(float3(0,0,-1),n);
    float horizon = r.y + .26*r.x + .21*sin(4*r.x + r.z + t*.6);
    float v = .045 + .52 * (1.0-smoothstep(-.68, .02, horizon));
    v += .45*exp(-16.0*powr(abs(horizon+.33),2.0));
    v += .90*exp(-90.0*powr(abs(horizon-.48),2.0));
    v += .37*exp(-22.0*powr(abs(horizon-.74),2.0));
    v *= .29 + .71*smoothstep(-.96,.14,r.z);
    v += .73*powr(saturate(-.85*r.x-.46*r.z), 7.0);
    v += .85*powr(saturate(.91*r.x-.39*r.z), 13.0);
    float rim = powr(saturate(1.0-n.z), 3.5);
    v = mix(v, mix(.99,.16,light),rim);
    half a = half(smoothstep(0.0, 1.0/scale,edge));
    return half4(half3(saturate(v)),1)*a*input.a;
}

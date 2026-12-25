// Ported from Spark: frontend/src/pages/voice/orb.ts (the orb's fragment shader, GLSL to Metal), and the edge
// light from docs/skydive-style-assistant-spec/mockups/src/1-edge.html. The port and its changes are in
// docs/research/edge-look.md §3.2–3.4. Spark is the owner's own project.

/// The overlay's Metal source, compiled at launch with `MTLDevice.makeLibrary(source:)`: this Mac has no Metal
/// Toolchain, and run-time compiling needs none (edge-look.md §3.1). `ShaderCompileTests` compiles it.
nonisolated enum OverlayShaders {
  static let vertex = "fullscreen_vertex"
  static let orb = "orb_fragment"
  static let edge = "edge_fragment"

  static let source = """
    // Sosia overlay shaders: Spark's orb (ported from GLSL) and the edge light.
    #include <metal_stdlib>
    using namespace metal;

    // ---------- shared ----------
    struct VOut { float4 position [[position]]; };

    // One triangle that covers the whole drawable; no vertex buffer.
    vertex VOut fullscreen_vertex(uint vid [[vertex_id]]) {
        float2 p = float2(float((vid << 1) & 2), float(vid & 2));
        VOut o; o.position = float4(p * 2.0 - 1.0, 0.0, 1.0); return o;
    }

    // ---------- the orb ----------
    struct OrbUniforms {
        float2 res;      // drawable size in pixels
        float  time;     // drift clock, seconds scaled by speed
        float  r;        // sphere radius as a share of half the drawable: 1 / halo
        float  level;    // smoothed voice level 0...1
        float  warp, bright, band, bandT, dim, glowA, night;
        float3 deep, body, light, glow;   // sRGB 0...1, as in Spark (not linear)
    };

    static float h3(float3 p) {
        p = fract(p * float3(0.1031, 0.1030, 0.0973));
        p += dot(p, p.yxz + 33.33);
        return fract((p.x + p.y) * p.z);
    }
    static float n3(float3 x) {
        float3 i = floor(x), f = fract(x); f = f * f * (3.0 - 2.0 * f);
        float a = mix(mix(h3(i), h3(i + float3(1,0,0)), f.x), mix(h3(i + float3(0,1,0)), h3(i + float3(1,1,0)), f.x), f.y);
        float b = mix(mix(h3(i + float3(0,0,1)), h3(i + float3(1,0,1)), f.x), mix(h3(i + float3(0,1,1)), h3(i + float3(1,1,1)), f.x), f.y);
        return mix(a, b, f.z);
    }
    static float fbm(float3 p) {
        float s = 0.0, a = 0.5;
        for (int i = 0; i < 4; i++) { s += a * n3(p); p = p * 2.02 + float3(1.7, 9.2, 3.1); a *= 0.5; }
        return s / 0.9375;
    }
    // GLSL mat3(...) takes columns; so does float3x3(float3, float3, float3).
    static float3x3 rotY(float a) { float c = cos(a), s = sin(a); return float3x3(float3(c, 0, -s), float3(0, 1, 0), float3(s, 0, c)); }
    static float3x3 rotX(float a) { float c = cos(a), s = sin(a); return float3x3(float3(1, 0, 0), float3(0, c, s), float3(0, -s, c)); }

    // fc: the pixel's position with y UP (GLSL gl_FragCoord convention). Returns premultiplied RGBA.
    static float4 orbColour(float2 fc, constant OrbUniforms& u) {
        float half_ = 0.5 * min(u.res.x, u.res.y);
        float2 p = (fc - 0.5 * u.res) / half_;
        float2 q = p / u.r; float r = length(q);
        float e = max(r - 1.0, 0.0);
        float halo = (exp(-e * (6.0 + 4.0 * u.night)) * (0.62 - 0.28 * u.night)
                    + exp(-e * (2.2 + 1.2 * u.night - u.level)) * (0.42 + 0.45 * u.level) * (1.0 - 0.4 * u.night)) * u.glowA;
        halo *= 1.0 - smoothstep(0.62 / u.r, 0.98 / u.r, r);
        float4 H = float4(u.glow * halo, halo);
        if (r > 1.0) return H;
        float z = sqrt(max(0.0, 1.0 - r * r));
        float3 n = float3(q, z);
        float3 sp = rotX(0.35) * rotY(u.time * 0.16) * n;
        float t = u.time;
        float3 w = float3(fbm(sp * 1.6 + float3(0.0, 0.0, t * 0.10)),
                          fbm(sp * 1.6 + float3(5.2, 1.3, -t * 0.08)),
                          fbm(sp * 1.6 + float3(2.1, 7.7, t * 0.07)));
        float f = fbm(sp * 2.2 + (w - 0.5) * u.warp * 2.6 + float3(0.0, t * 0.05, 0.0));
        float g = fbm(sp * 4.2 + (w - 0.5) * 1.5 - float3(t * 0.07));
        float3 L = normalize(float3(-0.45, 0.6, 0.66));
        float dif = clamp(dot(n, L), 0.0, 1.0);
        float3 col = mix(u.deep, u.body, smoothstep(0.22, 0.78, f));
        col = mix(col, u.light, smoothstep(0.52, 0.98, f * 0.72 + g * 0.42) * 0.9);
        col *= 0.8 + 0.32 * dif;
        col += u.light * powr(dif, 22.0) * (0.28 - 0.16 * u.night);
        float3 ax = normalize(float3(sin(u.bandT), 0.42, cos(u.bandT)));
        float dn_ = dot(n, ax);                         // GLSL had pow(dot, 2.0): negative base is NaN in Metal
        float band = exp(-(dn_ * dn_) * 70.0) * u.band;
        col = mix(col, u.light, clamp(band, 0.0, 1.0) * 0.85);
        float fr = powr(1.0 - z, 2.3);
        col = mix(col, mix(u.glow, float3(1.0), 0.45 - 0.3 * u.night), fr * (0.55 - 0.3 * u.night));
        col *= u.bright * (1.0 - 0.12 * u.night);
        col = mix(col, float3(dot(col, float3(0.299, 0.587, 0.114))), u.dim);
        float a = 1.0 - smoothstep(1.0 - 1.5 / (u.r * half_), 1.0, r);
        float4 o = float4(clamp(col, 0.0, 1.0), 1.0) * a + H * (1.0 - a);
        // dither, so the glow's long falloff doesn't band
        float d = fract(52.9829189 * fract(dot(fc, float2(0.06711056, 0.00583715)))) - 0.5;
        o.rgb = clamp(o.rgb + d / 255.0, 0.0, o.a);
        return o;
    }

    fragment float4 orb_fragment(VOut in [[stage_in]], constant OrbUniforms& u [[buffer(0)]]) {
        // Metal's [[position]] has y down; the GLSL shader expects y up (its light comes from the top left).
        float2 fc = float2(in.position.x, u.res.y - in.position.y);
        return orbColour(fc, u);
    }

    // ---------- the edge light ----------
    struct EdgeUniforms {
        float2 res;        // drawable size in pixels (the whole screen)
        float2 origin;     // this drawable's top-left within the screen, pixels (0 for one full-screen layer)
        float2 screen;     // the screen's size in pixels
        float  scale;      // pixels per point
        float  radius;     // the screen's corner radius, points
        float  angle;      // the conic gradient's start, radians, clockwise from 12 o'clock
        float  opacity;    // whole light: 0 asleep, 1 awake, 0.22 while confirming
        float  line;       // crisp line width, points: 3 + 3 lv
        float  band;       // wider band width, points: 6 + 10 lv
        float  blur;       // the band's blur, points: 10 + 16 lv (CSS blur radius = standard deviation)
        float  bandAlpha;  // 0.55 + 0.45 lv
        float3 glow, body; // palette colours (sRGB 0...1)
    };

    // Signed distance to a rounded box centred at 0 (negative inside).
    static float sdRoundBox(float2 p, float2 b, float r) {
        float2 q = abs(p) - b + r;
        return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    }

    // The mockup's conic gradient, premultiplied: stops in degrees, colour-mix alphas from the CSS.
    static float4 conic(float deg, float3 glow, float3 body) {
        const float  s[8] = { 0, 50, 110, 170, 200, 260, 330, 360 };
        const float  a[8] = { 0, 0.95, 0.85, 0, 0, 0.80, 0, 0 };
        float4 c[8];
        c[0] = float4(0); c[1] = float4(glow * a[1], a[1]); c[2] = float4(body * a[2], a[2]); c[3] = float4(0);
        c[4] = float4(0); c[5] = float4(glow * a[5], a[5]); c[6] = float4(0); c[7] = float4(0);
        for (int i = 0; i < 7; i++) {
            if (deg <= s[i + 1]) return mix(c[i], c[i + 1], (deg - s[i]) / (s[i + 1] - s[i]));
        }
        return float4(0);
    }

    // Approximate normal CDF (for the CSS blur pulling transparency in from beyond the screen's edge).
    static float phi(float x) { return 0.5 * (1.0 + tanh(0.7978845608 * (x + 0.044715 * x * x * x))); }

    fragment float4 edge_fragment(VOut in [[stage_in]], constant EdgeUniforms& u [[buffer(0)]]) {
        float2 px = in.position.xy + u.origin;                 // pixel in screen space, y down
        float2 pt = (px - 0.5 * u.screen) / u.scale;           // points from the centre
        float2 halfSize = 0.5 * u.screen / u.scale;
        float inside = -sdRoundBox(pt, halfSize, u.radius);    // points inwards from the edge
        float reach = max(u.line, u.band) + 1.0;
        if (inside > reach) return float4(0);                  // most of the screen: nothing to do
        float deg = fmod((atan2(pt.x, -pt.y) - u.angle) * 57.2957795 + 720.0, 360.0);   // MSL has no degrees()
        float4 c = conic(deg, u.glow, u.body);
        float aa = 1.0 / u.scale;                              // one pixel, in points
        float lineCov = clamp((u.line - inside) / aa + 0.5, 0.0, 1.0);
        float bandCov = clamp((u.band - inside) / aa + 0.5, 0.0, 1.0);
        float fade = phi(max(inside, 0.0) / max(u.blur, 0.001));   // as the CSS: half strength at the very edge
        float4 bandC = c * bandCov * fade * u.bandAlpha;
        float4 lineC = c * lineCov;
        float4 o = bandC + lineC * (1.0 - bandC.a);            // the band is painted over the line (CSS ::after over ::before)
        return o * u.opacity;
    }
    """
}

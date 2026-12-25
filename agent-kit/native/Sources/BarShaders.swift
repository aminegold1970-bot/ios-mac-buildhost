import Foundation

// Metal Shading Language sources compiled at runtime (makeLibrary(source:)).
enum BarShaders {
    static let scene = """
#include <metal_stdlib>
using namespace metal;

struct FrameU {
    float4x4 viewProj;
    float4x4 invViewProj;
    float4 cameraPos;   // xyz eye, w = exposure
    float4 fogColor;    // rgb, w = fog density
    float4 fogParams;   // x = height falloff, y = base height, z = max opacity, w = fog height
    float4 ambient;     // rgb, w = env reflection strength
    float4 misc;        // x = time, y = light count, z = debug mode, w = unused
    float4x4 shadowVP0; // world -> shadow atlas uv(tile) + depth
    float4x4 shadowVP1;
    float4x4 shadowVP2;
    float4x4 shadowVP3;
    float4 shadowMisc;  // x = shadow light count, y = atlas texel size, z = normal bias, w = depth bias
};

struct LightU {
    float4 pos;     // xyz position, w = type (0 dir, 1 point, 2 spot)
    float4 dir;     // xyz direction of travel, w = range
    float4 color;   // rgb, w = intensity
    float4 spot;    // x = cosOuter, y = cosInner, z = invSq (1/0), w = sourceRadius
};

struct ObjectU {
    float4x4 model;
    float4x4 normalMat;
    float4 tint;          // rgb tint, w = alpha
    float4 params0;       // x = roughOverride(<0 none), y = metalOverride(<0 none), z = spec, w = emissive strength
    float4 params1;       // x = normalScale, y = aoStrength, z = roughness bias, w = flags
    float4 emissiveColor; // rgb
    float4 uv;            // xy scale, zw offset
};

struct VIn {
    float3 pos [[attribute(0)]];
    float3 nrm [[attribute(1)]];
    float2 uv  [[attribute(2)]];
};

struct VOut {
    float4 clip [[position]];
    float3 wpos;
    float3 wnrm;
    float2 uv;
};

vertex VOut bar_vertex(VIn in [[stage_in]], constant FrameU& F [[buffer(1)]], constant ObjectU& O [[buffer(2)]]) {
    float4 wp = O.model * float4(in.pos, 1.0);
    VOut o;
    o.clip = F.viewProj * wp;
    o.wpos = wp.xyz;
    o.wnrm = (O.normalMat * float4(in.nrm, 0.0)).xyz;
    o.uv = in.uv * O.uv.xy + O.uv.zw;
    return o;
}

constexpr sampler smp(address::repeat, filter::linear, mip_filter::linear, max_anisotropy(8));
constexpr sampler smpClamp(address::clamp_to_edge, filter::linear, mip_filter::linear);
constexpr sampler smpShadow(address::clamp_to_edge, filter::nearest, mip_filter::none);

fragment float4 shadow_frag() {
    return float4(0.0);
}

static float barShadowFactor(texture2d<float> shTex, float4x4 m, float3 wpos, float3 geomN, float3 Ldir, float4 misc) {
    float nb = misc.z;
    float4 clip = m * float4(wpos + geomN * nb + Ldir * nb, 1.0);
    if (clip.w <= 1e-5) { return 1.0; }
    float3 p = clip.xyz / clip.w;
    float2 tile0 = floor(p.xy * 2.0) * 0.5;
    if (p.x < tile0.x || p.x > tile0.x + 0.5 || p.y < tile0.y || p.y > tile0.y + 0.5 || p.z <= 0.0 || p.z >= 1.0) { return 1.0; }
    float texel = misc.y;
    float2 tmin = tile0 + float2(texel, texel);
    float2 tmax = tile0 + float2(0.5 - texel, 0.5 - texel);
    float db = misc.w;
    float sum = 0.0;
    for (int dy = -1; dy <= 1; ++dy) {
        for (int dx = -1; dx <= 1; ++dx) {
            float2 uv = clamp(p.xy + float2(float(dx), float(dy)) * texel * 1.35, tmin, tmax);
            float d = shTex.sample(smpShadow, uv).r;
            sum += (p.z - db <= d) ? 1.0 : 0.0;
        }
    }
    return sum / 9.0;
}

static float3 srgbToLinear(float3 c) {
    // exact sRGB EOTF
    float3 lo = c / 12.92;
    float3 hi = pow((c + 0.055) / 1.055, 2.4);
    return select(hi, lo, c <= 0.04045);
}

static float3 acesFilm(float3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return saturate((x * (a * x + b)) / (x * (c * x + d) + e));
}

static float distributionGGX(float NdotH, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float d = (NdotH * NdotH) * (a2 - 1.0) + 1.0;
    return a2 / max(3.14159265359 * d * d, 1e-7);
}

fragment float4 bar_fragment(VOut in [[stage_in]],
                             constant FrameU& F [[buffer(0)]],
                             constant ObjectU& O [[buffer(1)]],
                             constant LightU* lights [[buffer(2)]],
                             texture2d<float> baseTex [[texture(0)]],
                             texture2d<float> normalTex [[texture(1)]],
                             texture2d<float> mapsTex [[texture(2)]],
                             texture2d<float> emisTex [[texture(3)]],
                             texture2d<float> shadowTex [[texture(4)]]) {
    const uint flags = uint(O.params1.w + 0.5);
    float4 baseS = baseTex.sample(smp, in.uv);
    float3 albedo = baseS.rgb;
    if (flags & 1u) { albedo = srgbToLinear(saturate(albedo)); }
    albedo *= O.tint.rgb;
    float alpha = baseS.a * O.tint.w;
    int dbgFlat = int(F.misc.z + 0.5);
    if (dbgFlat == 8) { return float4(0.85, 0.15, 0.15, 1.0); }

    // Unlit path (light planes, cone, movies, sprites): straight alpha; blend state picks additive/alpha
    if ((flags & 32u) != 0u) {
        // MI_LightShaftCone_Event000: additive god-ray shaft with world-Y top/bottom fades and soft rim
        float bottomY = O.emissiveColor.x;
        float topY = max(O.emissiveColor.y, bottomY + 1e-3);
        float yn = saturate((in.wpos.y - bottomY) / (topY - bottomY));
        float span = topY - bottomY;
        float bf = clamp(max(O.uv.x, 0.0) / span, 1e-4, 0.49);
        float tf = clamp(max(O.uv.y, 0.0) / span, 1e-4, 0.99);
        float bfade = smoothstep(0.0, bf, yn);
        float tfade = 1.0 - smoothstep(1.0 - tf, 1.0, yn);
        float3 Nc = normalize(in.wnrm);
        float3 Vc = normalize(F.cameraPos.xyz - in.wpos);
        float edge = pow(saturate(abs(dot(Nc, Vc))), max(O.emissiveColor.z, 0.01));
        return float4(albedo * edge * bfade * tfade * F.cameraPos.w, alpha);
    }
    if (flags & 4u) {
        // Unlit materials are authored in linear scene units like UE; camera exposure applies to them too.
        return float4(albedo * F.cameraPos.w, alpha);
    }

    float3 N = normalize(in.wnrm);
    if (!(flags & 16u)) { N = faceforward(N, -normalize(F.cameraPos.xyz - in.wpos), N); }
    float3 V = normalize(F.cameraPos.xyz - in.wpos);
    int dbg = int(F.misc.z + 0.5);
    if (dbg == 1) { return float4(albedo, 1.0); }
    if (dbg == 3) { return float4(float3(1.0, 0.0, 1.0) * (0.2 + 0.8 * saturate(dot(N, -V))), 1.0); }

    // Normal mapping using derivative cotangent frame
    float3 nTS = normalTex.sample(smp, in.uv).xyz * 2.0 - 1.0;
    nTS.xy *= O.params1.x;
    float2 duvdx = dfdx(in.uv);
    float2 duvdy = dfdy(in.uv);
    float3 dPdx = dfdx(in.wpos);
    float3 dPdy = dfdy(in.wpos);
    float3 dp2perp = cross(dPdy, N);
    float3 dp1perp = cross(N, dPdx);
    float3 T = dp2perp * duvdx.x + dp1perp * duvdy.x;
    float3 B = dp2perp * duvdx.y + dp1perp * duvdy.y;
    float invmax = rsqrt(max(dot(T, T), dot(B, B)) + 1e-12);
    float3 Nm = normalize(T * (invmax * nTS.x) + B * (invmax * nTS.y) + N * nTS.z);
    if (!(flags & 16u)) { Nm = faceforward(Nm, -V, Nm); }
    if (dbg == 2) { return float4(Nm * 0.5 + 0.5, 1.0); }
    if (dbg == 4) { return float4(albedo * max(dot(Nm, V), 0.0), 1.0); }

    float4 maps = mapsTex.sample(smp, in.uv);
    float ao = mix(1.0, maps.r, O.params1.y);
    float rough = (O.params0.x >= 0.0) ? O.params0.x : clamp(maps.g + O.params1.z, 0.04, 1.0);
    float metal = (O.params0.y >= 0.0) ? O.params0.y : saturate(maps.b);
    rough = clamp(rough, 0.045, 1.0);
    metal = saturate(metal);

    float3 diffuseColor = albedo * (1.0 - metal);
    float3 F0 = mix(float3(0.04 * O.params0.z), albedo, metal);
    float NdotV = max(dot(Nm, V), 1e-4);

    float3 col = float3(0.0);
    int n = int(F.misc.y + 0.5);
    for (int i = 0; i < n; ++i) {
        LightU L = lights[i];
        float3 Ldir;
        float3 radiance;
        if (L.pos.w < 0.5) {
            Ldir = normalize(-L.dir.xyz);
            radiance = L.color.rgb * L.color.w;
        } else {
            float3 d = L.pos.xyz - in.wpos;
            float dist2 = dot(d, d);
            float dist = sqrt(dist2);
            Ldir = d / max(dist, 1e-4);
            float range = max(L.dir.w, 0.01);
            float ratio = dist / range;
            float win = clamp(1.0 - ratio * ratio * ratio * ratio, 0.0, 1.0);
            win *= win;
            float atten;
            if (L.spot.z > 0.5) {
                atten = win / (dist2 + 1.0);
            } else {
                // legacy falloff (no inverse square): linear-ish smooth falloff
                atten = win / max(dist2 * 0.15 + 1.0, 1.0);
            }
            if (L.pos.w > 1.5) {
                float cd = dot(-Ldir, normalize(L.dir.xyz));
                float t = clamp((cd - L.spot.x) / max(L.spot.y - L.spot.x, 1e-4), 0.0, 1.0);
                atten *= t * t * (3.0 - 2.0 * t);
            }
            radiance = L.color.rgb * (L.color.w * atten);
        }
        float NdotL = max(dot(Nm, Ldir), 0.0);
        if (NdotL <= 0.0) { continue; }
        // shadow map lookup (tile index stored in spot.w; -1 = no shadow).
        // Note: int(-0.5) truncates to 0 in MSL, so test the sign before converting.
        if (L.spot.w >= 0.0) {
            int si = int(L.spot.w + 0.5);
            if (si >= 0 && si < 4) {
                float4x4 sm = F.shadowVP0;
                if (si == 1) { sm = F.shadowVP1; }
                else if (si == 2) { sm = F.shadowVP2; }
                else if (si == 3) { sm = F.shadowVP3; }
                float sh = barShadowFactor(shadowTex, sm, in.wpos, N, Ldir, F.shadowMisc);
                radiance *= sh;
            }
        }
        float3 H = normalize(Ldir + V);
        float NdotH = max(dot(Nm, H), 0.0);
        float VdotH = max(dot(V, H), 0.0);
        float D = distributionGGX(NdotH, rough);
        float k = (rough + 1.0) * (rough + 1.0) / 8.0;
        float G = (NdotL / (NdotL * (1.0 - k) + k)) * (NdotV / (NdotV * (1.0 - k) + k));
        float3 Fh = F0 + (float3(1.0) - F0) * pow(1.0 - VdotH, 5.0);
        float3 spec = (D * G / max(4.0 * NdotL * NdotV, 1e-4)) * Fh;
        col += (diffuseColor * 0.31830988618 + spec) * radiance * NdotL;
    }

    // Ambient / sky fill
    float hemi = 0.65 + 0.35 * Nm.y;
    col += diffuseColor * F.ambient.rgb * hemi * ao;
    float3 Rv = reflect(-V, Nm);
    float fres = pow(1.0 - NdotV, 5.0);
    float3 Fenv = F0 + (max(float3(1.0 - rough), F0) - F0) * fres;
    float3 envUp = mix(F.ambient.rgb * 0.35, F.ambient.rgb * 1.6, saturate(Rv.y * 0.5 + 0.5));
    col += envUp * Fenv * F.ambient.w * ao * (1.0 - rough * 0.6);

    // Emissive
    if (O.params0.w > 0.0) {
        float3 e = emisTex.sample(smp, in.uv).rgb;
        col += O.emissiveColor.rgb * e * O.params0.w;
    }

    col *= F.cameraPos.w; // exposure

    // Exponential height fog (UE style: integrated density along the view ray)
    float3 ro = F.cameraPos.xyz;
    float3 rd = in.wpos - ro;
    float dist = length(rd);
    if (dist > 1e-4 && F.fogColor.w > 0.0) {
        float k = max(F.fogParams.x, 1e-4);
        float baseH = F.fogParams.w;
        float roY = ro.y - baseH;
        float rdY = rd.y;
        float dy = rdY;
        float fogInt;
        if (abs(dy) < 1e-3) { fogInt = F.fogColor.w * exp(-k * roY) * dist; }
        else { fogInt = F.fogColor.w * dist * (exp(-k * roY) - exp(-k * (roY + dy))) / (k * dy); }
        float opacity = clamp(1.0 - exp(-fogInt), 0.0, F.fogParams.z);
        float3 fogCol = F.fogColor.rgb * F.cameraPos.w; // UE fog color is in exposed scene units
        col = mix(col, fogCol, opacity);
    }

    return float4(max(col, 0.0), 1.0);
}
"""

    static let fam = """
#include <metal_stdlib>
using namespace metal;

struct FamFrameU {
    float4x4 viewProj;
    float4 params;
};

struct FamObjectU {
    float4x4 model;
    float4 tint;   // rgb multiplier, w = alpha
    float4 key;    // x = key low, y = key high, z = reserved, w = mode (bit0 chroma key)
};

struct VIn {
    float3 pos [[attribute(0)]];
    float3 nrm [[attribute(1)]];
    float2 uv  [[attribute(2)]];
};

struct VOut {
    float4 clip [[position]];
    float2 uv;
};

vertex VOut fam_vertex(VIn in [[stage_in]], constant FamFrameU& F [[buffer(1)]], constant FamObjectU& O [[buffer(2)]]) {
    VOut o;
    o.clip = F.viewProj * O.model * float4(in.pos, 1.0);
    o.uv = in.uv;
    return o;
}

constexpr sampler famSmp(address::clamp_to_edge, filter::linear, mip_filter::linear);

static float3 famSrgbToLinear(float3 c) {
    float3 lo = c / 12.92;
    float3 hi = pow((c + 0.055) / 1.055, 2.4);
    return select(hi, lo, c <= 0.04045);
}

// Green-screen key (BaseM_ChromaKey). Output is display-referred sRGB, premultiplied,
// composited over the graded frame in a final pass so Femme stays crisp and true to the film.
fragment float4 fam_fragment(VOut in [[stage_in]],
                             constant FamFrameU& F [[buffer(0)]],
                             constant FamObjectU& O [[buffer(1)]],
                             texture2d<float> vidTex [[texture(0)]]) {
    uint mode = uint(O.key.w + 0.5);
    float2 sampleUV = in.uv;
    if ((mode & 2u) != 0u) {
        // 7x4 flipbook atlas (T_EVENT_000_060_Wave): cell index in key.z, row-major from the top-left
        float idx = O.key.z;
        float col = fmod(idx, 7.0);
        float row = floor(idx / 7.0);
        sampleUV = (in.uv + float2(col, row)) / float2(7.0, 4.0);
    }
    float4 s = vidTex.sample(famSmp, sampleUV); // raw sRGB-encoded video bytes
    float3 c = s.rgb;
    float alpha = 1.0;
    if ((mode & 1u) != 0u) {
        float rb = max(s.r, s.b);
        float d = s.g - rb;                       // green dominance
        alpha = 1.0 - smoothstep(O.key.x, O.key.y, d);
        if (d > 0.0) { c.g = min(s.g, rb + 0.03); } // despill fringe pixels
    }
    c = c * O.tint.rgb;
    // vignette / darken (matches post_frag)
    float2 q = (in.uv - 0.5) * float2(1.0, 0.82);
    float r = length(q) * 1.55;
    float vig = smoothstep(0.38, 1.05, r);
    c *= max(1.0 - saturate(F.params.x) * vig, 0.0) * F.params.y;
    float a = saturate(alpha * O.tint.w * s.a);
    return float4(c * a, a);
}
"""

    static let post = """
#include <metal_stdlib>
using namespace metal;

struct PostU {
    float4 p0; // x bloom strength, y bloom threshold, z vignette, w grain
    float4 p1; // x saturation, y contrast, z gamma, w offset
    float4 p2; // x contrastMid, y gainShadows, z gammaShadows, w blueCorrection
    float4 p3; // x time, y drunk level, z extra vignette, w overall gain
};

struct FOut {
    float4 pos [[position]];
    float2 uv;
};

vertex FOut fs_vertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    FOut o;
    o.uv = p;
    o.pos = float4(p.x * 2.0 - 1.0, 1.0 - p.y * 2.0, 0.0, 1.0);
    return o;
}

constexpr sampler smp(address::clamp_to_edge, filter::linear, mip_filter::linear);

// 2x2 box downsample: full-res scene -> half-res DOF buffer
fragment float4 dof_down_frag(FOut in [[stage_in]], texture2d<float> src [[texture(0)]]) {
    float2 texel = 1.0 / float2(src.get_width(), src.get_height());
    float3 c = src.sample(smp, in.uv + texel * float2(-0.5, -0.5)).rgb
             + src.sample(smp, in.uv + texel * float2( 0.5, -0.5)).rgb
             + src.sample(smp, in.uv + texel * float2(-0.5,  0.5)).rgb
             + src.sample(smp, in.uv + texel * float2( 0.5,  0.5)).rgb;
    return float4(c * 0.25, 1.0);
}

// 9-tap separable gaussian, dir.xy = offset in texels
fragment float4 dof_blur_frag(FOut in [[stage_in]], texture2d<float> src [[texture(0)]], constant float4& dir [[buffer(0)]]) {
    float2 texel = 1.0 / float2(src.get_width(), src.get_height());
    float2 d = dir.xy * texel;
    float3 c = src.sample(smp, in.uv).rgb * 0.227027;
    c += (src.sample(smp, in.uv + d * 1.0).rgb + src.sample(smp, in.uv - d * 1.0).rgb) * 0.1945946;
    c += (src.sample(smp, in.uv + d * 2.0).rgb + src.sample(smp, in.uv - d * 2.0).rgb) * 0.1216216;
    c += (src.sample(smp, in.uv + d * 3.0).rgb + src.sample(smp, in.uv - d * 3.0).rgb) * 0.0540540;
    c += (src.sample(smp, in.uv + d * 4.0).rgb + src.sample(smp, in.uv - d * 4.0).rgb) * 0.0162160;
    return float4(c, 1.0);
}

// composite blurred 3D background with premultiplied crisp Fam layer
fragment float4 combine_frag(FOut in [[stage_in]], texture2d<float> bg [[texture(0)]], texture2d<float> fam [[texture(1)]]) {
    float3 b = bg.sample(smp, in.uv).rgb;
    float4 f = fam.sample(smp, in.uv);
    float3 c = b * (1.0 - saturate(f.a)) + f.rgb;
    return float4(max(c, 0.0), 1.0);
}

static float3 srgbEncode(float3 c) {
    float3 lo = c * 12.92;
    float3 hi = 1.055 * pow(max(c, 0.0), 1.0 / 2.4) - 0.055;
    return select(hi, lo, c <= 0.0031308);
}

static float3 acesFilm(float3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return saturate((x * (a * x + b)) / (x * (c * x + d) + e));
}

static float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }

// Bright pass + 4x box downsample to half resolution
fragment float4 bright_frag(FOut in [[stage_in]], texture2d<float> src [[texture(0)]], constant PostU& P [[buffer(0)]]) {
    float2 texel = 1.0 / float2(src.get_width(), src.get_height());
    float2 uv = in.uv;
    float3 acc = float3(0.0);
    for (int i = 0; i < 4; ++i) {
        float2 o = float2((i & 1) ? 1.0 : -1.0, (i & 2) ? 1.0 : -1.0) * texel * 0.5;
        float3 c = src.sample(smp, uv + o).rgb;
        float l = luma(c);
        float w = max(l - P.p0.y, 0.0) / max(l, 1e-4);
        acc += c * w;
    }
    return float4(acc * 0.25, 1.0);
}

fragment float4 blur_frag(FOut in [[stage_in]], texture2d<float> src [[texture(0)]], constant float4& dir [[buffer(0)]]) {
    float2 texel = 1.0 / float2(src.get_width(), src.get_height());
    float2 d = dir.xy * texel;
    float3 c = src.sample(smp, in.uv).rgb * 0.227027;
    c += src.sample(smp, in.uv + d * 1.384615).rgb * 0.316216;
    c += src.sample(smp, in.uv - d * 1.384615).rgb * 0.316216;
    c += src.sample(smp, in.uv + d * 3.230769).rgb * 0.070270;
    c += src.sample(smp, in.uv - d * 3.230769).rgb * 0.070270;
    return float4(c, 1.0);
}

static float hash12(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

fragment float4 post_frag(FOut in [[stage_in]], texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]], constant PostU& P [[buffer(0)]]) {
    float3 c = scene.sample(smp, in.uv).rgb;
    float3 b = bloom.sample(smp, in.uv).rgb;
    c += b * P.p0.x;

    // exposure already applied in scene pass; tonemap
    c = acesFilm(max(c, 0.0) * P.p3.w);

    // colour grading (linear-ish)
    float l = luma(c);
    // saturation
    c = mix(float3(l), c, P.p1.x);
    // shadows: gamma lift + gain
    float sw = 1.0 - smoothstep(0.0, 0.45, l);
    c = pow(max(c, 1e-5), float3(1.0) / max(P.p2.z, 0.01));
    c *= mix(1.0, P.p2.y, sw);
    // blue correction pushes shadows cooler
    c.b *= 1.0 + P.p2.w * sw * 0.25;
    c.r *= 1.0 - P.p2.w * sw * 0.08;

    // gamma / contrast / offset
    c = pow(max(c, 0.0), float3(1.0 / max(P.p1.z, 0.01)));
    c = (c - 0.5) * P.p1.y + 0.5;
    c += P.p1.w;
    c = saturate(c);

    // vignette
    float2 q = (in.uv - 0.5) * float2(1.0, 0.82);
    float r = length(q) * 1.55;
    float vig = smoothstep(0.38, 1.05, r);
    c *= 1.0 - saturate(P.p0.z + P.p3.z) * vig;

    // encode to sRGB for the BGRA8 drawable
    float3 outC = srgbEncode(saturate(c));
    // film grain (display-referred, like UE's film grain pass)
    float g = hash12(in.uv * float2(1920.0, 1080.0) + float2(P.p3.x * 61.7, P.p3.x * 37.3)) - 0.5;
    outC = saturate(outC + g * P.p0.w * (0.35 + 0.65 * (1.0 - luma(outC))));
    return float4(outC, 1.0);
}
"""
}

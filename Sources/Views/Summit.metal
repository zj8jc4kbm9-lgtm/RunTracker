#include <metal_stdlib>
using namespace metal;

// Separate the ridge, white sky and lime trail in the original square mark.
// At rest bypass all processing so the final frame is the supplied artwork.
[[ stitchable ]] half4 summitReveal(float2 position, half4 color,
                                   float width, float letter, float tipY, float progress) {
    if (progress >= 1.0f) return color;
    float2 p = position * (1024.0f / max(1.0f, width));
    float3 rgb = float3(color.rgb);
    float lime = smoothstep(0.035f, 0.21f, rgb.g - rgb.b);
    float3 rock = mix(rgb, float3(0.052f), lime);
    float sky = smoothstep(0.64f, 0.89f, rock.r) * (1.0f - smoothstep(417.0f, 443.0f, p.y));
    float ridge = (1.0f - sky) * (1.0f - smoothstep(397.0f, 472.0f, p.y));
    ridge *= smoothstep(379.0f, 465.0f, p.x) * (1.0f - smoothstep(661.0f, 737.0f, p.x));
    float sweep = smoothstep(p.x - 100.0f, p.x + 100.0f, 160.0f + 700.0f * letter);
    float3 base = rock * mix(ridge * 1.55f, 1.0f, sweep);
    float trace = smoothstep(tipY - 5.0f, tipY + 5.0f, p.y);
    trace *= smoothstep(0.0f, 0.045f, progress);
    float3 result = mix(base, rgb, max(trace * lime, smoothstep(0.92f, 1.0f, progress)));
    return half4(half3(result), color.a);
}

// SPDX-License-Identifier: AGPL-3.0-only
// Fork: oyun modunda görüntünün kontrasta duyarlı keskinleştirmesi (yayın penceresindeki Sharpen.fx ile aynı hesap; AMD
// FidelityFX CAS fikri, sade hâli). RTX büyütmesinden sonraki ekran boyundaki kareye uygulanır: komşu piksellerin
// farkı kadar keskinleştirilir, zaten keskin kenarlar ve düz alanlar sertleşmez. Eskiden oyun modunda keskinleştirme
// yoktu; aynı ayardaki yayın penceresinden belirgin yumuşak görünüyordu.
// Derleme: python scripts/compile-shaders.py, sonra scripts/shader-bytes.py.

struct VsOut
{
    float4 pos : SV_Position;
};

Texture2D source : register(t0);

cbuffer Sharpen : register(b0)
{
    float4 settings; // x: güç (0..1), y, z: ekranın en ve boyu (piksel)
};

float3 at(int2 p)
{
    int2 last = int2(settings.yz) - 1;
    return source.Load(int3(clamp(p, int2(0, 0), last), 0)).rgb;
}

float4 ps(VsOut i) : SV_Target
{
    int2 p = int2(i.pos.xy);
    float3 c = at(p);
    float3 n = at(p + int2(0, -1));
    float3 s = at(p + int2(0, 1));
    float3 w = at(p + int2(-1, 0));
    float3 e = at(p + int2(1, 0));
    float3 lo = min(c, min(min(n, s), min(w, e)));
    float3 hi = max(c, max(max(n, s), max(w, e)));
    // Kenar ne kadar az kontrastlıysa o kadar keskinleştirilir.
    float3 amp = sqrt(saturate(min(lo, 1.0 - hi) / max(hi, 0.0001)));
    float peak = -1.0 / lerp(8.0, 4.5, settings.x);
    float3 weight = amp * peak;
    float3 result = (c + (n + s + w + e) * weight) / (1.0 + 4.0 * weight);
    return float4(saturate(result), 1);
}

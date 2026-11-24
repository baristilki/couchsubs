// SPDX-License-Identifier: AGPL-3.0-only
// Fork: oyun modunda altyazı katmanı (WPF'in çizdiği altyazı, kutular, ek alanlar) oyun karesinin üstüne tek pencerede
// basılır. Doku ekranla aynı boyda ve ön çarpımlı alfalıdır (Pbgra32): piksel doğrudan okunur, karışım
// One / InvSrcAlpha ile yapılır. Köşe ölçeklemesi yok: katman ekranın pikselleriyle çizilir.
// Derleme: python scripts/compile-shaders.py (Windows'un d3dcompiler_47.dll'i; Windows SDK gerekmez), sonra
// scripts/shader-bytes.py ile Views/GameModeShaders.cs yeniden üretilir.

struct VsOut
{
    float4 pos : SV_Position;
};

Texture2D overlay : register(t0);

float4 ps(VsOut i) : SV_Target
{
    return overlay.Load(int3(int2(i.pos.xy), 0));
}

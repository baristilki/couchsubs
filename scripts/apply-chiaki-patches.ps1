# SPDX-License-Identifier: AGPL-3.0-only
# Fork: third-party/patches/chiaki-*.patch yamalarını chiaki-ng alt modülüne, windows.yml ile aynı sırayla (ada göre)
# uygular. Yerel native derlemesi (cmake --build build\native) alt modülü olduğu gibi kullanır: yamalar uygulanmazsa
# DLL'de akış kurtarma (kaybolan IDR isteğinin yinelenmesi), 1 MB soket tamponu ve Takion istatistikleri olmaz
# (2026-12-03: yerel DLL'de hiçbiri yoktu; oyun görüntüsü paket kaybında donup kalıyordu).
# Yamalar aynı satırlara dokunduğu için tek tek değil, dizi olarak denetlenir: hepsi uygulanmışsa bir şey yapılmaz,
# alt modül temizse hepsi uygulanır, ikisi de değilse durulur.
#
#   powershell -ExecutionPolicy Bypass -File scripts\apply-chiaki-patches.ps1
$root = Split-Path $PSScriptRoot -Parent
$chiaki = Join-Path $root 'third-party\chiaki-ng'
$patches = @(Get-ChildItem (Join-Path $root 'third-party\patches') -Filter 'chiaki-*.patch' | Sort-Object Name | ForEach-Object { $_.FullName })
# Yamalar sırayla uygulandığından son yama ters yönde temiz geri alınabiliyorsa dizi uygulanmıştır.
& git -C $chiaki apply --check --reverse $patches[-1] 2>$null
if ($LASTEXITCODE -eq 0) { Write-Host "Yamaların hepsi zaten uygulanmış ($($patches.Count))."; exit 0 }

& git -C $chiaki diff --quiet
if ($LASTEXITCODE -ne 0) { Write-Error 'chiaki-ng alt modülünde başka değişiklikler var; yamalar uygulanmadı.'; exit 1 }

& git -C $chiaki apply @patches
if ($LASTEXITCODE -ne 0) { Write-Error 'Yamalar uygulanamadı.'; exit 1 }
$patches | ForEach-Object { Write-Host "uygulandı: $(Split-Path $_ -Leaf)" }
# SPDX-License-Identifier: AGPL-3.0-only
# Fork: oyun modu gölgelendiricilerini Windows'un kendi d3dcompiler_47.dll'iyle derler (Windows SDK'daki fxc gerekmez).
#   python scripts/compile-shaders.py
# Çıktı: windows/src/CouchSubs.App/Shaders/*.cso; ardından scripts/shader-bytes.py GameModeShaders.cs'i yeniden üretir.
import ctypes
import pathlib
import sys

if sys.platform != 'win32':
    sys.exit('yalnız Windows')

shaders = pathlib.Path(__file__).resolve().parent.parent / 'windows' / 'src' / 'CouchSubs.App' / 'Shaders'
compiler = ctypes.WinDLL('d3dcompiler_47.dll')


class Blob(ctypes.Structure):
    pass


BlobPtr = ctypes.POINTER(ctypes.c_void_p)


def compile_shader(source: pathlib.Path, entry: str, target: str, out: pathlib.Path):
    text = source.read_bytes()
    code = ctypes.c_void_p()
    errors = ctypes.c_void_p()
    hr = compiler.D3DCompile(text, len(text), str(source).encode(), None, None, entry.encode(), target.encode(),
                             1 << 15,  # D3DCOMPILE_OPTIMIZATION_LEVEL3
                             0, ctypes.byref(code), ctypes.byref(errors))

    def blob_bytes(blob):
        vtbl = ctypes.cast(ctypes.cast(blob, ctypes.POINTER(ctypes.c_void_p))[0], ctypes.POINTER(ctypes.c_void_p))
        get_pointer = ctypes.WINFUNCTYPE(ctypes.c_void_p, ctypes.c_void_p)(vtbl[3])
        get_size = ctypes.WINFUNCTYPE(ctypes.c_size_t, ctypes.c_void_p)(vtbl[4])
        return ctypes.string_at(get_pointer(blob), get_size(blob))

    if hr != 0:
        message = blob_bytes(errors).decode(errors='replace') if errors else ''
        sys.exit(f'{source.name} {entry}: derlenemedi (0x{hr & 0xffffffff:08x}) {message}')
    out.write_bytes(blob_bytes(code))
    print('derlendi:', out.name, out.stat().st_size, 'bayt')


compile_shader(shaders / 'GameBlur.hlsl', 'vs', 'vs_4_0', shaders / 'GameBlur.vs.cso')
compile_shader(shaders / 'GameBlur.hlsl', 'ps', 'ps_4_0', shaders / 'GameBlur.ps.cso')
compile_shader(shaders / 'GameOverlay.hlsl', 'ps', 'ps_4_0', shaders / 'GameOverlay.ps.cso')
compile_shader(shaders / 'GameSharpen.hlsl', 'ps', 'ps_4_0', shaders / 'GameSharpen.ps.cso')

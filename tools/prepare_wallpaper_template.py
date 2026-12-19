"""Copy a Godot PE template and declare Windows 8+ layered-child awareness.

Run BEFORE embedding the PCK. Never edit the installed Godot/template binaries.
"""
import argparse
import ctypes
from ctypes import wintypes
from pathlib import Path
import shutil
import xml.etree.ElementTree as ET
from windows_icon_resources import install_icon, verify_icon

COMPAT = "urn:schemas-microsoft-com:compatibility.v1"
WIN10 = "{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}"


def is_windows8_aware(path: Path) -> bool:
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.LoadLibraryExW.argtypes = [wintypes.LPCWSTR, wintypes.HANDLE, wintypes.DWORD]
    kernel.LoadLibraryExW.restype = wintypes.HMODULE
    kernel.FindResourceW.argtypes = [wintypes.HMODULE, ctypes.c_void_p, ctypes.c_void_p]
    kernel.FindResourceW.restype = ctypes.c_void_p
    kernel.SizeofResource.argtypes = [wintypes.HMODULE, ctypes.c_void_p]
    kernel.SizeofResource.restype = wintypes.DWORD
    kernel.LoadResource.argtypes = [wintypes.HMODULE, ctypes.c_void_p]
    kernel.LoadResource.restype = ctypes.c_void_p
    kernel.LockResource.argtypes = [ctypes.c_void_p]
    kernel.LockResource.restype = ctypes.c_void_p
    kernel.FreeLibrary.argtypes = [wintypes.HMODULE]
    module = kernel.LoadLibraryExW(str(path.resolve()), None, 0x22)
    if not module:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        resource = kernel.FindResourceW(module, 1, 24)
        if not resource:
            return False
        data = ctypes.string_at(kernel.LockResource(kernel.LoadResource(module, resource)), kernel.SizeofResource(module, resource))
        root = ET.fromstring(data.rstrip(b"\x00"))
        guids = {"{4a2f28e3-53b9-4441-ba9c-d69d4a4a6e38}", "{1f676c76-80e1-4239-95bb-83d0f6d0da78}", WIN10}
        return any(node.get("Id", "").lower() in guids for node in root.iter(f"{{{COMPAT}}}supportedOS"))
    finally:
        kernel.FreeLibrary(module)


def prepare(source: Path, target: Path, icon: Path | None = None) -> None:
    if source.resolve() == target.resolve():
        raise ValueError("Use a separate output template; do not modify the original")
    if source.read_bytes()[-4:] == b"GDPC":
        raise ValueError("Template required: changing resources after PCK embedding is unsafe")
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.LoadLibraryExW.argtypes = [wintypes.LPCWSTR, wintypes.HANDLE, wintypes.DWORD]
    kernel.LoadLibraryExW.restype = wintypes.HMODULE
    kernel.FindResourceW.argtypes = [wintypes.HMODULE, ctypes.c_void_p, ctypes.c_void_p]
    kernel.FindResourceW.restype = ctypes.c_void_p
    kernel.SizeofResource.argtypes = [wintypes.HMODULE, ctypes.c_void_p]
    kernel.SizeofResource.restype = wintypes.DWORD
    kernel.LoadResource.argtypes = [wintypes.HMODULE, ctypes.c_void_p]
    kernel.LoadResource.restype = ctypes.c_void_p
    kernel.LockResource.argtypes = [ctypes.c_void_p]
    kernel.LockResource.restype = ctypes.c_void_p
    kernel.FreeLibrary.argtypes = [wintypes.HMODULE]
    callback_type = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HMODULE, ctypes.c_void_p, ctypes.c_void_p, wintypes.WORD, ctypes.c_ssize_t)
    kernel.EnumResourceLanguagesW.argtypes = [wintypes.HMODULE, ctypes.c_void_p, ctypes.c_void_p, callback_type, ctypes.c_ssize_t]
    kernel.BeginUpdateResourceW.argtypes = [wintypes.LPCWSTR, wintypes.BOOL]
    kernel.BeginUpdateResourceW.restype = wintypes.HANDLE
    kernel.UpdateResourceW.argtypes = [wintypes.HANDLE, ctypes.c_void_p, ctypes.c_void_p, wintypes.WORD, ctypes.c_void_p, wintypes.DWORD]
    kernel.EndUpdateResourceW.argtypes = [wintypes.HANDLE, wintypes.BOOL]
    module = kernel.LoadLibraryExW(str(source.resolve()), None, 0x22)
    if not module:
        raise ctypes.WinError(ctypes.get_last_error())
    languages = []
    try:
        resource = kernel.FindResourceW(module, 1, 24)  # RT_MANIFEST / CREATEPROCESS_MANIFEST_RESOURCE_ID
        if not resource:
            raise ctypes.WinError(ctypes.get_last_error())
        data = ctypes.string_at(kernel.LockResource(kernel.LoadResource(module, resource)), kernel.SizeofResource(module, resource))
        callback = callback_type(lambda _module, _type, _name, language, _param: languages.append(language) or True)
        if not kernel.EnumResourceLanguagesW(module, 24, 1, callback, 0):
            raise ctypes.WinError(ctypes.get_last_error())
    finally:
        kernel.FreeLibrary(module)
    ET.register_namespace("", "urn:schemas-microsoft-com:asm.v1")
    ET.register_namespace("compat", COMPAT)
    root = ET.fromstring(data.rstrip(b"\x00"))
    compat = root.find(f"{{{COMPAT}}}compatibility")
    if compat is None:
        compat = ET.SubElement(root, f"{{{COMPAT}}}compatibility")
    app = compat.find(f"{{{COMPAT}}}application")
    if app is None:
        app = ET.SubElement(compat, f"{{{COMPAT}}}application")
    if not any(node.get("Id", "").lower() == WIN10 for node in app):
        ET.SubElement(app, f"{{{COMPAT}}}supportedOS", {"Id": WIN10})
    payload = ET.tostring(root, encoding="utf-8", xml_declaration=True)
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, target)
    if icon is not None:
        install_icon(target, icon)
    update = kernel.BeginUpdateResourceW(str(target.resolve()), False)
    if not update:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        buffer = ctypes.create_string_buffer(payload)
        for language in languages:
            if not kernel.UpdateResourceW(update, 24, 1, language, buffer, len(payload)):
                raise ctypes.WinError(ctypes.get_last_error())
        if not kernel.EndUpdateResourceW(update, False):
            raise ctypes.WinError(ctypes.get_last_error())
        update = None
    finally:
        if update:
            kernel.EndUpdateResourceW(update, True)
    if not is_windows8_aware(target):
        raise RuntimeError("Output manifest verification failed")
    if icon is not None:
        verify_icon(target, icon)
    print(f"PREPARED {target} Windows 10/11-aware (original manifest settings preserved)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("target", type=Path)
    parser.add_argument("--icon", type=Path, help="Project ICO; applied before the compatibility manifest and PCK")
    args = parser.parse_args()
    prepare(args.source, args.target, args.icon)

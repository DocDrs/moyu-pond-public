"""Install/verify ICO resources before PCK embedding; keep PE manifests intact."""
import argparse
import ctypes
from ctypes import wintypes
import hashlib
from pathlib import Path
import struct


def read_ico(data):
    if len(data)<6: raise ValueError("Truncated ICO")
    reserved,kind,count=struct.unpack_from('<HHH',data)
    if reserved!=0 or kind!=1 or not 1<=count<=256 or len(data)<6+16*count:
        raise ValueError("Invalid ICO header")
    result=[]
    for i in range(count):
        entry=struct.unpack_from('<BBBBHHII',data,6+16*i)
        width,height,colors,pad,planes,bits,size,offset=entry
        if pad or not size or offset<6+16*count or offset+size>len(data):
            raise ValueError("Invalid ICO frame range")
        result.append((entry[:6],data[offset:offset+size]))
    return result


def _kernel():
    k=ctypes.WinDLL('kernel32',use_last_error=True)
    k.LoadLibraryExW.argtypes=[wintypes.LPCWSTR,wintypes.HANDLE,wintypes.DWORD]
    k.LoadLibraryExW.restype=wintypes.HMODULE
    k.FreeLibrary.argtypes=[wintypes.HMODULE]
    k.FindResourceExW.argtypes=[wintypes.HMODULE,ctypes.c_void_p,ctypes.c_void_p,wintypes.WORD]
    k.FindResourceExW.restype=ctypes.c_void_p
    k.SizeofResource.argtypes=[wintypes.HMODULE,ctypes.c_void_p]
    k.SizeofResource.restype=wintypes.DWORD
    k.LoadResource.argtypes=[wintypes.HMODULE,ctypes.c_void_p]
    k.LoadResource.restype=ctypes.c_void_p
    k.LockResource.argtypes=[ctypes.c_void_p]
    k.LockResource.restype=ctypes.c_void_p
    k.BeginUpdateResourceW.argtypes=[wintypes.LPCWSTR,wintypes.BOOL]
    k.BeginUpdateResourceW.restype=wintypes.HANDLE
    k.UpdateResourceW.argtypes=[wintypes.HANDLE,ctypes.c_void_p,ctypes.c_void_p,wintypes.WORD,ctypes.c_void_p,wintypes.DWORD]
    k.UpdateResourceW.restype=wintypes.BOOL
    k.EndUpdateResourceW.argtypes=[wintypes.HANDLE,wintypes.BOOL]
    k.EndUpdateResourceW.restype=wintypes.BOOL
    return k


def _name(value):
    return ctypes.c_void_p(value) if isinstance(value,int) else ctypes.cast(ctypes.c_wchar_p(value),ctypes.c_void_p)


def _inventory(k,module,kind):
    names=[]
    name_callback=ctypes.WINFUNCTYPE(wintypes.BOOL,wintypes.HMODULE,ctypes.c_void_p,ctypes.c_void_p,ctypes.c_ssize_t)
    def collect(_module,_kind,pointer,_param):
        value=int(pointer or 0)
        names.append(value if value<=65535 else ctypes.wstring_at(value))
        return True
    callback=name_callback(collect)
    k.EnumResourceNamesW.argtypes=[wintypes.HMODULE,ctypes.c_void_p,name_callback,ctypes.c_ssize_t]
    k.EnumResourceNamesW.restype=wintypes.BOOL
    if not k.EnumResourceNamesW(module,kind,callback,0):
        if ctypes.get_last_error() in (1813,1814): return []
        raise ctypes.WinError(ctypes.get_last_error())
    result=[]
    language_callback=ctypes.WINFUNCTYPE(wintypes.BOOL,wintypes.HMODULE,ctypes.c_void_p,ctypes.c_void_p,wintypes.WORD,ctypes.c_ssize_t)
    k.EnumResourceLanguagesW.argtypes=[wintypes.HMODULE,ctypes.c_void_p,ctypes.c_void_p,language_callback,ctypes.c_ssize_t]
    k.EnumResourceLanguagesW.restype=wintypes.BOOL
    for name in names:
        cb=language_callback(lambda _m,_k,_n,language,_p: result.append((name,language)) or True)
        if not k.EnumResourceLanguagesW(module,kind,_name(name),cb,0):
            raise ctypes.WinError(ctypes.get_last_error())
    return result


def _read(k,module,kind,name,language):
    resource=k.FindResourceExW(module,kind,_name(name),language)
    if not resource: raise ctypes.WinError(ctypes.get_last_error())
    size=k.SizeofResource(module,resource)
    return ctypes.string_at(k.LockResource(k.LoadResource(module,resource)),size)


def install_icon(path,icon):
    if path.read_bytes()[-4:]==b'GDPC': raise ValueError("Do not modify resources after PCK embedding")
    frames=read_ico(icon.read_bytes())
    k=_kernel()
    module=k.LoadLibraryExW(str(path.resolve()),None,0x22)
    if not module: raise ctypes.WinError(ctypes.get_last_error())
    try:
        groups=_inventory(k,module,14) or [(1,0)]
        previous=_inventory(k,module,3)
    finally: k.FreeLibrary(module)
    update=k.BeginUpdateResourceW(str(path.resolve()),False)
    if not update: raise ctypes.WinError(ctypes.get_last_error())
    def put(kind,name,language,data):
        buffer=ctypes.create_string_buffer(data) if data is not None else None
        if not k.UpdateResourceW(update,kind,_name(name),language,buffer,len(data) if data is not None else 0):
            raise ctypes.WinError(ctypes.get_last_error())
    try:
        for name,language in previous: put(3,name,language,None)
        for language in {language for _,language in groups}:
            for index,(_,payload) in enumerate(frames,1): put(3,index,language,payload)
        group=struct.pack('<HHH',0,1,len(frames))
        for index,(entry,payload) in enumerate(frames,1): group+=struct.pack('<BBBBHHIH',*entry,len(payload),index)
        for name,language in groups: put(14,name,language,group)
        if not k.EndUpdateResourceW(update,False): raise ctypes.WinError(ctypes.get_last_error())
        update=None
    finally:
        if update: k.EndUpdateResourceW(update,True)
    verify_icon(path,icon)


def verify_icon(path,icon):
    frames=read_ico(icon.read_bytes())
    expected=sorted((entry[0] or 256,entry[1] or 256,hashlib.sha256(data).hexdigest()) for entry,data in frames)
    k=_kernel()
    module=k.LoadLibraryExW(str(path.resolve()),None,0x22)
    if not module: raise ctypes.WinError(ctypes.get_last_error())
    try:
        groups=_inventory(k,module,14)
        if not groups: raise ValueError("Executable contains no icon groups")
        for name,language in groups:
            group=_read(k,module,14,name,language)
            if len(group)<6: raise ValueError("Truncated icon group")
            reserved,kind,count=struct.unpack_from('<HHH',group)
            if reserved or kind!=1 or len(group)!=6+14*count: raise ValueError("Invalid icon group")
            actual=[]
            for i in range(count):
                width,height,_,_,_,_,size,resource=struct.unpack_from('<BBBBHHIH',group,6+14*i)
                payload=_read(k,module,3,resource,language)
                if len(payload)!=size: raise ValueError("Icon group size mismatch")
                actual.append((width or 256,height or 256,hashlib.sha256(payload).hexdigest()))
            if sorted(actual)!=expected: raise ValueError("Executable icon differs from project ICO")
        return len(groups),len(frames)
    finally: k.FreeLibrary(module)


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('executable',type=Path)
    parser.add_argument('icon',type=Path)
    parser.add_argument("--require-manifest",action="store_true")
    args=parser.parse_args()
    groups,frames=verify_icon(args.executable,args.icon)
    if args.require_manifest:
        from prepare_wallpaper_template import is_windows8_aware
        if not is_windows8_aware(args.executable): raise ValueError("Windows 8+ compatibility manifest missing")
    print(f'WINDOWS_ICON_RESOURCE groups={groups} frames={frames} matches_project=true manifest_required={args.require_manifest}')

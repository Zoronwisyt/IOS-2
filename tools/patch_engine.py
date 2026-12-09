#!/usr/bin/env python3
"""
Alight Motion 6.2.60 (Build 869) — Engine-Level Metal Shader + Native Import Patcher & IPA Packer
Targets:
  - Tiles Fix: Hardware address::clamp_to_zero on textureSampler in both MSL codegen paths
  - Effects Stability: Division-by-zero-proof mod() + isfinite()/FP16-safe fragment epilogue
  - Native Project/Link Import Fix:
      * Bypass sign_in_disabled_pp_import sign-in abort for sideloaded link imports
      * Bypass PackageImporter maxFFVer (<= 0x6b / 107), preset, and strict supportedEffectIds aborts
      * Register CFBundleDocumentTypes & UTImportedTypeDeclarations (.amproj, .xml, .ampreset, .zip)

Does NOT touch any BuiltinEffects/*.xml files.
"""

import hashlib
import os
import plistlib
import shutil
import struct
import sys
import zipfile
from dataclasses import dataclass

WORKSPACE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_DIR = os.path.join(WORKSPACE, "Alight Motion", "Payload", "AlightMotion.app")
BIN_PATH = os.path.join(APP_DIR, "AlightMotion")
PLIST_PATH = os.path.join(APP_DIR, "Info.plist")
BACKUP_PATH = os.path.join(WORKSPACE, "backups", "AlightMotion.6.2.60.869.orig")
PLIST_BACKUP_PATH = os.path.join(WORKSPACE, "backups", "Info.plist.6.2.60.869.orig")
PAYLOAD_DIR = os.path.join(WORKSPACE, "Alight Motion", "Payload")
OUT_IPA = os.path.join(WORKSPACE, "AlightMotion_6.2.60_EngineFix.ipa")
DYLIB_SRC = os.path.join(WORKSPACE, "tweak", "AMImportFix", "build", "AMImportFix.dylib")
DYLIB_DEST = os.path.join(APP_DIR, "Frameworks", "AMImportFix.dylib")
DYLIB_LOAD_PATH = b"@rpath/AMImportFix.dylib"

NEW_BUNDLE_ID = "com.alightcreative.motion.enginefix"
NEW_DISPLAY_NAME = "Alight Motion+"

EXPECTED_MAGIC = 0xFEEDFACF
EXPECTED_CPUTYPE = 0x0100000C  # CPU_TYPE_ARM64
EXPECTED_UUID = "83b26e67defe3ddb9f91482e576a3570"
EXPECTED_SIZE = 58_654_720


@dataclass(frozen=True)
class PatchSlot:
    name: str
    file_offset: int
    exact_len: int
    expected_prefix: bytes
    replacement_core: bytes
    pad_mode: str  # "trailing_space", "before_fragment", "trailing_newline_space"


@dataclass(frozen=True)
class BinaryPatch:
    name: str
    file_offset: int
    expected_bytes: bytes
    replacement_bytes: bytes
    note: str


# Verified on Alight Motion 6.2.60 (Build 869), ARM64, UUID 83b26e67defe3ddb9f91482e576a3570
# All offsets are Mach-O file offsets (== RVA for __TEXT.__text, unslid VA = 0x100000000 + offset).
IMPORT_BINARY_PATCHES = [
    BinaryPatch(
        name="link_signin_bypass",
        file_offset=0x2637AC,
        expected_bytes=bytes.fromhex("48020036"),      # tbz w8, #0, #0x1002637f4 (sign_in_required)
        replacement_bytes=bytes.fromhex("1F2003D5"),   # nop -> proceed directly to resolveDynamicLink
        note="Bypass sign_in_required abort when opening project links on sideloaded builds",
    ),
    BinaryPatch(
        name="link_post_meta_signin_bypass",
        file_offset=0x269340,
        expected_bytes=bytes.fromhex("151E0036"),      # tbz w21, #0, #0x100269700
        replacement_bytes=bytes.fromhex("F0000014"),   # b #0x100269700 -> skip wrong-account/sign_in_required block (0x10026a3b8)
        note="Bypass post-getProjectMetadata sign_in_required/account-mismatch prompt on link import",
    ),
    BinaryPatch(
        name="link_sub_required_bypass",
        file_offset=0x269764,
        expected_bytes=bytes.fromhex("00400036"),      # tbz w0, #0, #0x100269f64 (sub-required-size / sub-required-other)
        replacement_bytes=bytes.fromhex("1F2003D5"),   # nop -> proceed directly to PackageImporter (0x100323a40)
        note="Bypass membership_required_for_download(_size) sign-up paywall prompt on link import",
    ),
    BinaryPatch(
        name="pkg_compat_preset_bypass",
        file_offset=0x323EF4,
        expected_bytes=bytes.fromhex("C8000036"),      # tbz w8, #0, #0x100323f0c
        replacement_bytes=bytes.fromhex("1F2003D5"),   # nop -> skip preset incompatibility loop
        note="Allow preset packages without remote flag rejection",
    ),
    BinaryPatch(
        name="pkg_compat_maxffver_bypass",
        file_offset=0x323EFC,
        expected_bytes=bytes.fromhex("ED030054"),      # b.le #0x100323f78 (after cmp x26, #0x6b)
        replacement_bytes=bytes.fromhex("1F000014"),   # b #0x100323f78 (unconditional)
        note="Allow importing projects created on newer Alight Motion builds (maxFFVer > 107)",
    ),
    BinaryPatch(
        name="pkg_compat_effects_bypass",
        file_offset=0x323F94,
        expected_bytes=bytes.fromhex("74010036"),      # tbz w20, #0, #0x100323fc0
        replacement_bytes=bytes.fromhex("1F2003D5"),   # nop -> mark .compatible (w1=1) and preserve all supported effects/keyframes/layers
        note="Do not abort entire project import when one effect ID is outside local supportedEffectIds",
    ),
]


def build_padded(slot: PatchSlot) -> bytes:
    core = slot.replacement_core
    if len(core) > slot.exact_len:
        raise ValueError(
            f"Slot {slot.name}: replacement ({len(core)} B) exceeds exact_len ({slot.exact_len} B)"
        )
    diff = slot.exact_len - len(core)
    if slot.pad_mode == "trailing_space":
        out = core + (b" " * diff)
    elif slot.pad_mode == "before_fragment":
        marker = b"\nfragment half4 "
        idx = core.index(marker)
        out = core[:idx] + (b" " * diff) + core[idx:]
    elif slot.pad_mode == "trailing_newline_space":
        out = core + (b" " * diff)
    else:
        raise ValueError(f"Unknown pad_mode: {slot.pad_mode}")
    assert len(out) == slot.exact_len
    assert b"\x00" not in out
    return out


PATCH_SLOTS = [
    PatchSlot(
        name="textureSampler_wrapper",
        file_offset=0x2A17710,
        exact_len=539,
        expected_prefix=b"\n};\n\ntypedef float4 vec4;",
        replacement_core=(
            b"\n};\n"
            b"typedef float4 vec4;\n"
            b"typedef float3 vec3;\n"
            b"typedef float2 vec2;\n"
            b"typedef float2x2 mat2;\n"
            b"typedef float3x3 mat3;\n"
            b"typedef float4x4 mat4;\n"
            b"constexpr sampler textureSampler(mag_filter::linear,min_filter::linear,address::clamp_to_zero);\n"
            b"vec4 shadeFragment(AC_FragShaderInput ac,AC_ShaderParams p,AC_ImageParams img);\n"
            b"typedef struct{float4x4 transform;}VertexUniforms;\n"
            b"vertex VertexOut effect_vertex(const device packed_float4* vertexArray [[buffer(0)]],"
            b"const device VertexUniforms* uniforms [[buffer(1)]],unsigned int vid [[vertex_id]]){\n"
        ),
        pad_mode="trailing_space",
    ),
    PatchSlot(
        name="mod_and_wrapper",
        file_offset=0x2A17930,
        exact_len=596,
        expected_prefix=b"\n}\n\nfloat mod(float x, float y)",
        replacement_core=(
            b"\n}\n"
            b"float mod(float x,float y){return y==0.?0.:x-y*floor(x/y);}\n"
            b"#define _AM(T) T mod(T x,T y){T z=select(y,T(1.),y==T(0.));return select(x-z*floor(x/z),T(0.),y==T(0.));}\n"
            b"_AM(vec2)\n"
            b"_AM(vec3)\n"
            b"_AM(vec4)\n"
            b"#undef _AM\n"
            b"float atan(float x,float y){return atan2(x,y);}\n"
            b"struct AC_ShaderWrapper{\n"
            b"vec4 gl_FragColor;\n"
            b"AC_FragShaderInput ac__ac;\n"
            b"vec4 texture2D(texture2d<half> texture,vec2 position){return vec4(texture.sample(textureSampler,position));}\n"
            b"vec4 texture2DCv(texture2d<half> texture,vec2 position){\n"
        ),
        pad_mode="trailing_space",
    ),
    PatchSlot(
        name="effect_fragment_wrapper",
        file_offset=0x2A17D60,
        exact_len=318,
        expected_prefix=b"\n\n    wrapper.ac__ac = *shaderInUniforms;",
        replacement_core=(
            b"\n"
            b"wrapper.ac__ac=*shaderInUniforms;"
            b"wrapper.ac__ac.screenNorm=in.texCoord;"
            b"wrapper.ac__ac.layerNorm=(vec4(in.texCoord,0,1)*wrapper.ac__ac.screenToLayer).xy;"
            b"wrapper.ac__ac.fragmentCoord=vec4(in.texCoord,0,1);"
            b"wrapper.main();"
            b"vec4 c=wrapper.gl_FragColor;"
            b"return half4(clamp(select(vec4(0),c,isfinite(c)),-65504.,65504.));\n}\n"
        ),
        pad_mode="trailing_newline_space",
    ),
    PatchSlot(
        name="textureSampler_direct",
        file_offset=0x2A183A0,
        exact_len=361,
        expected_prefix=b"\n} AC_ImageParams;\n\ntypedef float4 vec4;",
        replacement_core=(
            b"\n} AC_ImageParams;\n"
            b"typedef float4 vec4;\n"
            b"typedef float3 vec3;\n"
            b"typedef float2 vec2;\n"
            b"typedef float2x2 mat2;\n"
            b"typedef float3x3 mat3;\n"
            b"typedef float4x4 mat4;\n"
            b"constexpr sampler textureSampler(mag_filter::linear,min_filter::linear,address::clamp_to_zero);\n"
            b"vec4 texture2DInternal(AC_FragShaderInput ac__ac,texture2d<half> texture,vec2 position){\n"
        ),
        pad_mode="trailing_space",
    ),
    PatchSlot(
        name="mod_and_direct",
        file_offset=0x2A186A0,
        exact_len=504,
        expected_prefix=b"\n}\n\nfloat mod(float x, float y)",
        replacement_core=(
            b"\n}\n"
            b"float mod(float x,float y){return y==0.?0.:x-y*floor(x/y);}\n"
            b"#define _AM(T) T mod(T x,T y){T z=select(y,T(1.),y==T(0.));return select(x-z*floor(x/z),T(0.),y==T(0.));}\n"
            b"_AM(vec2)\n"
            b"_AM(vec3)\n"
            b"_AM(vec4)\n"
            b"#undef _AM\n"
            b"float atan(float x,float y){return atan2(x,y);}\n"
            b"fragment half4 effect_fragment(VertexOut in [[stage_in]],"
            b"const device AC_ShaderParams *uniforms [[buffer(0)]],"
            b"const device AC_FragShaderInput *shaderInUniforms [[buffer(1)]]"
        ),
        pad_mode="before_fragment",
    ),
    PatchSlot(
        name="effect_fragment_direct",
        file_offset=0x2A18910,
        exact_len=316,
        expected_prefix=b"\n    shaderIn = *shaderInUniforms;",
        replacement_core=(
            b"\n"
            b"shaderIn=*shaderInUniforms;"
            b"shaderIn.screenNorm=in.texCoord;"
            b"shaderIn.layerNorm=(vec4(in.texCoord,0,1)*shaderIn.screenToLayer).xy;"
            b"shaderIn.fragmentCoord=vec4(in.texCoord,0,1);"
            b"params=*uniforms;"
            b"vec4 c=shadeFragment(shaderIn,params,imgparams);"
            b"return half4(clamp(select(vec4(0),c,isfinite(c)),-65504.,65504.));\n}\n"
        ),
        pad_mode="trailing_newline_space",
    ),
]


def validate_macho(data: bytes) -> None:
    if len(data) != EXPECTED_SIZE:
        raise RuntimeError(f"Unexpected binary size: {len(data)} != {EXPECTED_SIZE}")
    magic, cputype, _, _, ncmds, sizeofcmds, _, _ = struct.unpack_from("<IIIIIIII", data, 0)
    if magic != EXPECTED_MAGIC or cputype != EXPECTED_CPUTYPE:
        raise RuntimeError(f"Unexpected Mach-O header: magic=0x{magic:x}, cputype=0x{cputype:x}")
    off = 32
    found_uuid = None
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == 0x1B:  # LC_UUID
            found_uuid = data[off + 8 : off + 24].hex()
            break
        off += cmdsize
    if found_uuid != EXPECTED_UUID:
        raise RuntimeError(f"UUID mismatch: {found_uuid} != {EXPECTED_UUID}")


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def patch_binary() -> None:
    os.makedirs(os.path.dirname(BACKUP_PATH), exist_ok=True)
    if not os.path.exists(BACKUP_PATH):
        shutil.copy2(BIN_PATH, BACKUP_PATH)
        print(f"[backup] Saved original binary to {BACKUP_PATH}")
    else:
        print(f"[backup] Restoring clean baseline from {BACKUP_PATH}")
        shutil.copy2(BACKUP_PATH, BIN_PATH)

    raw = bytearray(open(BIN_PATH, "rb").read())
    validate_macho(raw)
    orig_sha = sha256_bytes(raw)
    print(f"[verify] Mach-O ARM64 UUID={EXPECTED_UUID} OK (sha256={orig_sha[:16]}...)")

    for slot in PATCH_SLOTS:
        end = slot.file_offset + slot.exact_len
        existing = bytes(raw[slot.file_offset : end])
        if raw[end] != 0:
            raise RuntimeError(f"Slot {slot.name}: missing NUL terminator at 0x{end:x}")
        if not existing.startswith(slot.expected_prefix):
            raise RuntimeError(f"Slot {slot.name}: unexpected bytes at 0x{slot.file_offset:x}")
        patched = build_padded(slot)
        raw[slot.file_offset : end] = patched
        print(f"[patch] {slot.name:24s} @ 0x{slot.file_offset:x} ({len(slot.replacement_core):3d}/{slot.exact_len:3d} B) OK")

    for bp in IMPORT_BINARY_PATCHES:
        end = bp.file_offset + len(bp.expected_bytes)
        existing = bytes(raw[bp.file_offset : end])
        if existing != bp.expected_bytes:
            raise RuntimeError(
                f"BinaryPatch {bp.name} @ 0x{bp.file_offset:x}: expected {bp.expected_bytes.hex()}, got {existing.hex()}"
            )
        raw[bp.file_offset : end] = bp.replacement_bytes
        print(f"[patch] {bp.name:26s} @ 0x{bp.file_offset:x} ({bp.expected_bytes.hex()} -> {bp.replacement_bytes.hex()}) OK")

    with open(BIN_PATH, "wb") as f:
        f.write(raw)

    # Inject @rpath/AMImportFix.dylib if compiled dylib is present
    inject_dylib_if_present()

    # Readback verification
    verify_data = open(BIN_PATH, "rb").read()
    validate_macho(verify_data)
    for slot in PATCH_SLOTS:
        end = slot.file_offset + slot.exact_len
        assert verify_data[end] == 0, f"NUL corrupted at {slot.name}"
        assert verify_data[slot.file_offset : end] == build_padded(slot), f"Readback mismatch at {slot.name}"
    for bp in IMPORT_BINARY_PATCHES:
        end = bp.file_offset + len(bp.replacement_bytes)
        assert verify_data[bp.file_offset : end] == bp.replacement_bytes, f"Readback mismatch at {bp.name}"
    new_sha = sha256_bytes(verify_data)
    print(f"[verify] All {len(PATCH_SLOTS)} shader slots + {len(IMPORT_BINARY_PATCHES)} import patches verified on readback (sha256={new_sha[:16]}...)")


def inject_dylib_if_present() -> None:
    if not os.path.exists(DYLIB_SRC):
        print(f"[dylib] Skipping injection (not built yet: {DYLIB_SRC})")
        return

    os.makedirs(os.path.dirname(DYLIB_DEST), exist_ok=True)
    shutil.copy2(DYLIB_SRC, DYLIB_DEST)
    print(f"[dylib] Copied {DYLIB_SRC} -> {DYLIB_DEST} ({os.path.getsize(DYLIB_DEST):,} B)")

    raw = bytearray(open(BIN_PATH, "rb").read())
    magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from("<IIIIIIII", raw, 0)
    end_lc = 32 + sizeofcmds

    # Check if already injected
    if DYLIB_LOAD_PATH in raw[32:end_lc]:
        print(f"[dylib] LC_LOAD_DYLIB {DYLIB_LOAD_PATH.decode()} already present")
        return

    # Build LC_LOAD_DYLIB (0xC) command, 8-byte aligned
    name_offset = 24
    name_padded = DYLIB_LOAD_PATH + b"\x00"
    while (name_offset + len(name_padded)) % 8 != 0:
        name_padded += b"\x00"
    cmdsize = name_offset + len(name_padded)

    # Verify zero padding after load commands before __text (0x4000)
    if end_lc + cmdsize > 0x4000 or any(b != 0 for b in raw[end_lc : end_lc + cmdsize]):
        raise RuntimeError(f"Insufficient zero header padding at 0x{end_lc:x} for {cmdsize} B LC_LOAD_DYLIB")

    lc_bytes = struct.pack("<IIIIII", 0xC, cmdsize, name_offset, 2, 0x00010000, 0x00010000) + name_padded
    raw[end_lc : end_lc + cmdsize] = lc_bytes
    struct.pack_into("<II", raw, 16, ncmds + 1, sizeofcmds + cmdsize)

    with open(BIN_PATH, "wb") as f:
        f.write(raw)
    print(f"[dylib] Injected LC_LOAD_DYLIB {DYLIB_LOAD_PATH.decode()} @ 0x{end_lc:x} ({cmdsize} B, ncmds={ncmds + 1})")


def pack_ipa() -> None:
    if os.path.exists(OUT_IPA):
        os.remove(OUT_IPA)
    file_count = 0
    print(f"[pack] Creating {OUT_IPA} from {PAYLOAD_DIR} ...")
    with zipfile.ZipFile(OUT_IPA, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        base_parent = os.path.dirname(PAYLOAD_DIR)
        for root, dirs, files in os.walk(PAYLOAD_DIR):
            dirs.sort()
            files.sort()
            for fn in files:
                full = os.path.join(root, fn)
                arcname = os.path.relpath(full, base_parent).replace("\\", "/")
                zi = zipfile.ZipInfo(arcname)
                zi.compress_type = zipfile.ZIP_DEFLATED
                # Preserve Unix executable permission on Mach-O binaries & dylibs
                if arcname.endswith("/AlightMotion") or arcname.endswith(".dylib") or "/Frameworks/" in arcname:
                    zi.external_attr = 0o100755 << 16
                else:
                    zi.external_attr = 0o100644 << 16
                with open(full, "rb") as src:
                    zf.writestr(zi, src.read())
                file_count += 1
    ipa_sz = os.path.getsize(OUT_IPA)
    print(f"[pack] Done: {OUT_IPA} ({file_count:,} files, {ipa_sz / (1024*1024):.2f} MB)")


def patch_plist() -> None:
    os.makedirs(os.path.dirname(PLIST_BACKUP_PATH), exist_ok=True)
    if not os.path.exists(PLIST_BACKUP_PATH):
        shutil.copy2(PLIST_PATH, PLIST_BACKUP_PATH)
    with open(PLIST_BACKUP_PATH, "rb") as f:
        plist = plistlib.load(f)
    old_id = plist.get("CFBundleIdentifier")
    plist["CFBundleIdentifier"] = NEW_BUNDLE_ID
    plist["CFBundleDisplayName"] = NEW_DISPLAY_NAME
    plist["LSSupportsOpeningDocumentsInPlace"] = True
    plist["UIFileSharingEnabled"] = True

    # Ensure URL schemes include alightmotion, original bundle ID, and patched bundle ID
    url_types = list(plist.get("CFBundleURLTypes", []))
    existing_schemes = {s for ut in url_types for s in ut.get("CFBundleURLSchemes", [])}
    if NEW_BUNDLE_ID not in existing_schemes:
        url_types.append({
            "CFBundleTypeRole": "Editor",
            "CFBundleURLName": "com.alightcreative.motion.enginefix.links",
            "CFBundleURLSchemes": [NEW_BUNDLE_ID],
        })
    plist["CFBundleURLTypes"] = url_types

    # Register native document types (.amproj, .xml, .ampreset, .zip) so iOS Files/Share Sheet opens them directly
    plist["CFBundleDocumentTypes"] = [
        {
            "CFBundleTypeName": "Alight Motion Project Package",
            "CFBundleTypeRole": "Editor",
            "LSHandlerRank": "Owner",
            "LSItemContentTypes": ["com.alightcreative.motion.amproj"],
        },
        {
            "CFBundleTypeName": "Alight Motion Preset",
            "CFBundleTypeRole": "Editor",
            "LSHandlerRank": "Owner",
            "LSItemContentTypes": ["com.alightcreative.motion.ampreset"],
        },
        {
            "CFBundleTypeName": "Alight Motion XML Project",
            "CFBundleTypeRole": "Editor",
            "LSHandlerRank": "Alternate",
            "LSItemContentTypes": ["public.xml"],
        },
        {
            "CFBundleTypeName": "Alight Motion Archive",
            "CFBundleTypeRole": "Editor",
            "LSHandlerRank": "Alternate",
            "LSItemContentTypes": ["public.zip-archive"],
        },
    ]
    plist["UTImportedTypeDeclarations"] = [
        {
            "UTTypeIdentifier": "com.alightcreative.motion.amproj",
            "UTTypeDescription": "Alight Motion Project Package",
            "UTTypeConformsTo": ["public.zip-archive", "public.data"],
            "UTTypeTagSpecification": {
                "public.filename-extension": ["amproj"],
                "public.mime-type": ["application/zip", "application/octet-stream"],
            },
        },
        {
            "UTTypeIdentifier": "com.alightcreative.motion.ampreset",
            "UTTypeDescription": "Alight Motion Preset",
            "UTTypeConformsTo": ["public.zip-archive", "public.data"],
            "UTTypeTagSpecification": {
                "public.filename-extension": ["ampreset"],
                "public.mime-type": ["application/zip", "application/octet-stream"],
            },
        },
    ]

    with open(PLIST_PATH, "wb") as f:
        plistlib.dump(plist, f)
    with open(PLIST_PATH, "rb") as f:
        check = plistlib.load(f)
    assert check["CFBundleIdentifier"] == NEW_BUNDLE_ID
    assert len(check.get("CFBundleDocumentTypes", [])) == 4
    assert len(check.get("UTImportedTypeDeclarations", [])) == 2
    print(f"[plist] CFBundleIdentifier: {old_id} -> {NEW_BUNDLE_ID} (DisplayName: {NEW_DISPLAY_NAME}, DocumentTypes: 4)")


if __name__ == "__main__":
    patch_binary()
    patch_plist()
    pack_ipa()

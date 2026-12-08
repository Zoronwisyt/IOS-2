---
title: Alight Motion 6.2.60 (869) — Native Project & Link Import Fix
tags:
  - alight-motion
  - ios
  - reverse-engineering
  - import-fix
  - build-6.2.60
---

# Alight Motion `6.2.60` (Build `869`) — Native Project & Link Import Fix

Target binary: `Alight Motion/Payload/AlightMotion.app/AlightMotion`
- Architecture: ARM64 (`0xfeedfacf`, `cputype=0x100000c`, `cryptid=0`)
- Baseline UUID: `83b26e67defe3ddb9f91482e576a3570`
- Patched SHA-256 (with Tiles/Effects + Import fixes): `f3a7e1b5ec20c9e8...`

## 1. Root Causes Verified in `6.2.60 (869)`

1. **Missing Document Types in `Info.plist`**:
   - `CFBundleDocumentTypes`, `UTImportedTypeDeclarations`, and `UTExportedTypeDeclarations` were all empty in `Info.plist.6.2.60.869.orig`, preventing iOS Files, AirDrop, Safari, and Share Sheet from opening `.amproj`, `.xml`, `.ampreset`, and `.zip` project files directly into `AppDelegate.application:openURL:options:`.
   - `CFBundleURLSchemes` did not include the sideloaded `com.alightcreative.motion.enginefix` identifier.

2. **Sign-In Gate on Project Package Links (`0x1002637ac`)**:
   - Before invoking `resolveDynamicLink` (`0x10026406c`), Alight Motion checks the remote config flag `sign_in_disabled_pp_import` (`tbz w8, #0, #0x1002637f4`). On sideloaded builds where Firebase/Apple Sign-In is unavailable, this aborts with `sign_in_required`.

3. **Strict Version & Effect-ID Compatibility Aborts (`PackageImporter.swift`, `0x100323ef4..0x100323fc0`)**:
   - `0x100323ef4`: Rejects packages containing `"preset"` when a remote flag is off (`w1 = 4`, `alink_incompatible`).
   - `0x100323ef8..0x100323efc`: Hard-caps `SharedProjectPackageInfo.maxFFVer` at `107` (`cmp x26, #0x6b; b.le #0x100323f78`), aborting projects exported from newer Alight Motion builds with `"The package is not compatible with this version of AM"` / `"Check for Update"`.
   - `0x100323f84..0x100323f94`: Calls `0x100322cd0` to test whether every effect ID in the package is in local `supportedEffectIds`; if even one effect ID is missing, `tbz w20, #0, #0x100323fc0` aborts the entire import instead of importing all supported effects, keyframes, effect settings, layers, animations, and media.

4. **Main Menu Direct Import Entry Point (`_TtC12AlightMotion6MainVC`)**:
   - Native `Homepage/XMLImportView.swift` is buried inside the Homepage module and only exposes XML upload.
   - `tweak/AMImportFix/AMImportFix.m` swizzles `_TtC12AlightMotion6MainVC`'s `viewDidLoad` (`0x100509b4c`) via pure `libobjc` (no Substrate required) to place a direct **Import** button on `MainVC.topBar` (with safe-area fallback), supporting `.amproj` / `.xml` / `.ampreset` / `.zip` picking (copied into `Documents/Inbox/` with `file://` & `content://` -> `amproj:` media URI repair) and direct `alight.link` / `alight.page.link` / `alightmotion://` link pasting.

## 2. Exact Binary Patch Table (Build `6.2.60 (869)`, File Offset == RVA)

| Patch Name | File Offset | Unslid VA | Original Bytes | Original Insn | Patched Bytes | Patched Insn |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `link_signin_bypass` | `0x2637ac` | `0x1002637ac` | `48 02 00 36` | `tbz w8, #0, #0x1002637f4` | `1f 20 03 d5` | `nop` |
| `pkg_compat_preset_bypass` | `0x323ef4` | `0x100323ef4` | `c8 00 00 36` | `tbz w8, #0, #0x100323f0c` | `1f 20 03 d5` | `nop` |
| `pkg_compat_maxffver_bypass` | `0x323efc` | `0x100323efc` | `ed 03 00 54` | `b.le #0x100323f78` | `1f 00 00 14` | `b #0x100323f78` |
| `pkg_compat_effects_bypass` | `0x323f94` | `0x100323f94` | `74 01 00 36` | `tbz w20, #0, #0x100323fc0` | `1f 20 03 d5` | `nop` |

## 3. Verified ObjC Targets for `AMImportFix.dylib`

| Class | Symbol / Selector | Verified Address (Unslid VA) |
| :--- | :--- | :--- |
| `_TtC12AlightMotion6MainVC` | Class | `0x103299ef0` |
| `_TtC12AlightMotion6MainVC` | `viewDidLoad` | `0x100509b4c` |
| `_TtC12AlightMotion6MainVC` | `topBar` | `0x100509080` |
| `_TtC12AlightMotion11AppDelegate` | `application:openURL:options:` | `0x1001ec6f4` |
| `_TtC12AlightMotion11AppDelegate` | `application:continueUserActivity:restorationHandler:` | `0x1001ec81c` |

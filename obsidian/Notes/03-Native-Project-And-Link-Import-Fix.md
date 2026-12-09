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

2. **Sign-In & Membership Sign-Up Gates on Project Package Links (`0x1002637ac`, `0x100269340`, `0x100269764`)**:
   - `0x1002637ac`: Before invoking `resolveDynamicLink` (`0x10026406c`), Alight Motion checks `sign_in_disabled_pp_import` (`tbz w8, #0, #0x1002637f4`). On sideloaded builds where Firebase/Apple Sign-In is unavailable, this aborts with `sign_in_required` (`importing_project_sign_in_required_desc`).
   - `0x100269340`: After `getProjectMetadata` returns, `tbz w21, #0, #0x100269700` enters a membership/account-mismatch branch (`0x100269460` -> `0x100269b60` -> `0x10026a3b8`) that presents `sign_in_required` / `sign_in_required_desc`. Patched to unconditional `b #0x100269700` (`f0 00 00 14`).
   - `0x100269764`: After checking `status == "allowed"`, `tbz w0, #0, #0x100269f64` branches to `"sub-required-size"` (`membership_required_for_download_size`) or `"sub-required-other"` (`membership_required_for_download`) membership sign-up prompts instead of proceeding to `PackageImporter` (`0x100323a40`). Patched to `nop` (`1f 20 03 d5`).
   - Runtime guard in `tweak/AMImportFix/AMImportFix.m`: Swizzles `UIViewController.presentViewController:animated:completion:` and `AppDelegate`'s `openURL` / `continueUserActivity` to suppress any stray sign-in/sign-up/membership prompts during an active link-import window, extract Alight links cleanly from surrounding text (including `alightcreative.com/am/share/...` and zero-width characters), fall back to `com.alightcreative.motion://`, and prevent `AMStudioShellView` from covering native import subviews.

   - **Firebase Cloud Functions `"INTERNAL"` Error Fix (Sideloaded Auth + Bundle ID)**:
     - Live-verified against `us-central1-alight-creative.cloudfunctions.net`: `getProjectMetadata`, `getProjectMetadataMela`, and `requestProjectDownload` all return HTTP `500 {"error":{"message":"INTERNAL","status":"INTERNAL"}}` when called without a Firebase `Authorization: Bearer <idToken>` header.
     - Google Identity Toolkit (`accounts:signUp?key=AIzaSyCVtn-wKgkQmkVclv4iV4Vm8gK95InfFHQ`) rejects `X-Ios-Bundle-Identifier: com.alightcreative.motion.enginefix` with HTTP `403 PERMISSION_DENIED`, but returns HTTP `200` with a valid anonymous `idToken` when `X-Ios-Bundle-Identifier: com.alightcreative.motion` is sent.
     - `AMImportFix.m` swizzles `NSMutableURLRequest` header setters (`setValue:forHTTPHeaderField:`, `addValue:forHTTPHeaderField:`, `setAllHTTPHeaderFields:`) to spoof `X-Ios-Bundle-Identifier` -> `com.alightcreative.motion`, pre-warms a cached anonymous Firebase `idToken` at launch, and swizzles the concrete `NSURLSession` class (`object_getClass([NSURLSession sharedSession])`) `dataTaskWithRequest:` / `downloadTaskWithRequest:` methods to inject `Authorization: Bearer <idToken>` on `cloudfunctions.net` and `Authorization: Firebase <idToken>` on `firebasestorage.googleapis.com` whenever `Authorization` is absent.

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
| `link_post_meta_signin_bypass` | `0x269340` | `0x100269340` | `15 1e 00 36` | `tbz w21, #0, #0x100269700` | `f0 00 00 14` | `b #0x100269700` |
| `link_sub_required_bypass` | `0x269764` | `0x100269764` | `00 40 00 36` | `tbz w0, #0, #0x100269f64` | `1f 20 03 d5` | `nop` |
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

## 4. Verified Native Swift Project-Open ABI (`AMDirectOpenSceneFromURL`, Build `6.2.60 (869)`)

| Function / Metadata | Unslid VA | Role |
| :--- | :--- | :--- |
| `Foundation.URL` metadata accessor | `0x1025b2098` | Runtime VWT size & destroy for Swift `URL` |
| `URL._unconditionallyBridgeFromObjectiveC(_:)` | `0x1025b2020` | Bridges `NSURL` into Swift `URL` buffer (`x8`) |
| `AlightMotion.SceneInfo` metadata accessor | `0x1003c5d54` | Runtime VWT size & destroy for `SceneInfo` (`0x1003c6b10` is `Optional<SceneInfo>`) |
| `FileManagerExt.loadSceneInfo(url:isElement:)` | `0x100244ed8` | Parses `.xml` `URL` into `SceneInfo` (`x8`), throws in `x21` |
| `openProject(sceneInfo:)` | `0x100507f78` | Resolves `MainNC` -> `MainVC` (`ProjectOpenDelegate`) and pushes `ProjectEditVC` |
| `swift_errorRelease` | `0x1025bb56c` | Releases thrown Swift error in `x21` |

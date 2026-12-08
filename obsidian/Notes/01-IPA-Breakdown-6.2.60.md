---
title: Alight Motion 6.2.60 (869) — IPA Breakdown & V1 Target Map
tags:
  - alight-motion
  - ios
  - reverse-engineering
  - build-6.2.60
---

# Alight Motion `6.2.60` (Build `869`) — IPA Breakdown

Verified directly from `Alight Motion/Payload/AlightMotion.app/` on 2026-12-07.

## 1. Bundle & Mach-O Metadata

| Field | Verified Value |
| :--- | :--- |
| Bundle ID | `com.alightcreative.motion` |
| Version / Build | `6.2.60` (`869`) |
| Minimum OS | iOS `14.4` |
| Xcode Build | `17C52` |
| Executable | `AlightMotion` (`58,654,720` bytes / `55.94 MB`) |
| Architecture | ARM64 (`cputype=0x100000c`, `magic=0xfeedfacf`) |
| UUID | `83b26e67defe3ddb9f91482e576a3570` |
| Encryption | `cryptid=0` (decrypted; `cryptoff=0x4000`, `cryptsize=0x2f14000`) |
| URL Schemes | `alightmotion`, `com.alightcreative.motion`, Firebase, Facebook, TikTok |

### Embedded Frameworks & Injected Dylibs
- `@rpath/AlightMotion.dylib` (`7,165,104` B) — existing sideloaded tweak using pure `libobjc` swizzling (`class_copyMethodList`, `method_setImplementation`, `class_replaceMethod`)
- `@rpath/blatantsPatch.dylib` (`70,848` B) — existing sideloaded entitlements patch (`LSBundleProxy`, `CKEntitlements`)
- `@rpath/AppLovinSDK.framework`, `@rpath/AppLovinQualityService.framework`, `@rpath/Lottie.framework`, `@rpath/libswift_Concurrency.dylib`

### Key Mach-O Sections (`AlightMotion`)
- `__TEXT.__text`: `vm=0x100004000`, `size=0x25ad57c`, `foff=0x4000`
- `__TEXT.__objc_classname`: `vm=0x1028ea478`, `size=0xfa54` (`3,043` class names)
- `__TEXT.__objc_methname`: `vm=0x1028f9ecc`, `size=0xd926a` (`33,847` selectors)
- `__TEXT.__cstring`: `vm=0x1029f8420`, `size=0x1f9f60` (`49,334` strings; `159` `AlightMotion/*.swift` paths)
- `__DATA_CONST.__objc_classlist`: `vm=0x10310e0c0`, `size=0x6f28`

---

## 2. V1 Target Map (Mapped to Verified Files & Symbols)

| V1 Feature | Delivery Layer | Verified Targets in `6.2.60 (869)` |
| :--- | :--- | :--- |
| **Tiles Fix** | Bundle XML shader (+ optional overdraw/render hook) | `BuiltinEffects/tile.xml` (`overdraw="true"`, `max-overdraw="0.5"`, `srcType="content"`, `texture2DCv(inputImg.texture, (vec4(scaledCoord,0.0,1.0)*acLayerToScreen).xy)`) |
| **Effects Stability** | Bundle XML shaders + shader runtime | `BuiltinEffects/*.xml` (`322` files; `132` omit `precision="high"`, `18` use unstable `sin()`-based `rand()`), `AlightMotion/AlightEffectShader.swift`, `AlightMotion/MPSEffectShader.swift`, `AlightMotion/VisualEffectParser.swift` |
| **Native Link Importing** | Runtime tweak dylib (`libobjc`/Swift) | `Info.plist` (`alightmotion://`, `com.alightcreative.motion://`), `AlightMotion/AMFileImporter.swift`, `AlightMotion/PackageImporter.swift`, `AlightMotion/URLExt.swift`, `resolveDynamicLink` |
| **Performance** | Runtime tweak dylib | `AlightMotion/AMRenderer.swift` (`_TtC12AlightMotion10AMRenderer`, `_TtC12AlightMotion12AMRenderPass`), `AlightMotion/AMCompositorMetal.swift` |
| **Keyframes** | Runtime tweak dylib | `AlightMotion/Easing.swift`, `AlightMotion/EasingPanelEditStateManager.swift`, `AlightMotion/UIBezierPath+Superpowers.swift` |
| **Workflow** | Runtime tweak dylib | `AlightMotion/TimelineViewController.swift`, `AlightMotion/TimelineViewController+EditInteraction.swift`, `AlightMotion/TimelineView.swift`, `AlightMotion/TimelineRetimeInteraction.swift` |
| **Stability** | Runtime tweak dylib | Guards on `AMRenderer`, `AMCompositorMetal`, `AlightEffectShader`, memory-warning cache eviction |

---

## 3. Open Unknowns (Not Yet Dumped / Verified)
- Exact Swift/ObjC method signatures and RVAs inside `AMRenderer`, `AMCompositorMetal`, `AMFileImporter`, `PackageImporter`, `EasingPanelEditStateManager`, and `TimelineViewController` (need full `__objc_classlist` + `__swift5_types` method dump / IDA or Ghidra disassembly).
- Exact behavior of `overdraw="true"` and `max-overdraw` in `VisualEffectParser.swift` / `AMCompositorMetal.swift` (whether increasing `max-overdraw` or changing UV handling in `tile.xml` alone prevents off-screen clamping without clipping).
- Target build environment for compiling the injected `.dylib` (WSL + Theos/clang, macOS Xcode, or GitHub Actions).

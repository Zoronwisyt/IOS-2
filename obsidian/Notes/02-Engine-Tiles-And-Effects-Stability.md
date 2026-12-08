---
title: Alight Motion 6.2.60 (869) — Metal Engine Fix for Tiles & Effects Stability
tags:
  - alight-motion
  - metal
  - shaders
  - tiles-fix
  - effects-stability
  - build-6.2.60
---

# Alight Motion `6.2.60` (Build `869`) — Engine-Level Tiles & Effects Stability Fix

Target binary: `Alight Motion/Payload/AlightMotion.app/AlightMotion`
- Architecture: ARM64 (`0xfeedfacf`, `cputype=0x100000c`, `cryptid=0`)
- UUID: `83b26e67defe3ddb9f91482e576a3570`
- Bundle XMLs modified: **None** (all `322` files in `BuiltinEffects/*.xml` left untouched)

## 1. Root Causes Verified in `AlightEffectShader.swift` (`0x10020a024..0x10020b1c8`)

Alight Motion compiles all `322` built-in XML shaders at runtime into Metal Shading Language (MSL) using two codegen paths in `AlightEffectShader.swift`:
- **Wrapper path (`AC_ShaderWrapper`)**: `0x10020a024..0x10020a284`
- **Direct path (`shadeFragment`)**: `0x10020b024..0x10020b1c8`

Both paths append immutable Swift static string literals from `__TEXT.__cstring` (`0x102a16d00..0x102a18a60`) with exact compile-time byte lengths.

### Root Cause A — Tiles Off-Screen Streaks & Stretched Pixels
Both MSL templates define:
```metal
constexpr sampler textureSampler (mag_filter::linear, min_filter::linear);
```
Because `address::` is omitted, Metal defaults to `address::clamp_to_edge`. When a layer with Tiles moves beyond the render target overdraw bounds (`vToRSpace` outside `[0, 1]`), `texture.sample(textureSampler, rSpace)` clamps to the border texel and smears 1-pixel streaks across every repeated tile.

**Engine Fix:** Add `address::clamp_to_zero` to `textureSampler` in both templates (`0x2a17710` and `0x2a183a0`). Hardware bilinear filtering cleanly returns `(0, 0, 0, 0)` outside `[0, 1]` with zero edge smearing and zero extra ALU cost.

### Root Cause B — Effects Flickering (`mod` Divide-by-Zero + FP16 NaN/Inf Poisoning)
1. Both templates define `mod(x, y)` as `x - y * floor(x / y)`. Whenever a keyframed parameter crosses `y == 0.0`, `x / 0.0` evaluates to `Inf` and `0.0 * Inf` yields `NaN`.
2. Both `effect_fragment` entry points return `half4(wrapper.gl_FragColor)` / `half4(shadeFragment(...))` directly with no finiteness or FP16 range guard. Any `NaN`, `±Inf`, or value `> 65504.0` writes `NaN`/`Inf` into the render target, poisoning downstream blur/glow/compositor passes and causing black-box or full-frame flickering.

**Engine Fix:**
1. Replace all 4 `mod()` overloads (`float`, `vec2`, `vec3`, `vec4`) in `0x2a17930` and `0x2a186a0` with division-by-zero-proof, branchless `select()` implementations preserving implicit scalar-to-vector overload resolution.
2. Sanitize fragment output in both `effect_fragment` epilogues (`0x2a17d60` and `0x2a18910`) via `select(vec4(0.), _c, isfinite(_c))` and `clamp(_c, vec4(-65504.), vec4(65504.))` before converting to `half4`.

## 2. Exact Patch Table (Build `6.2.60 (869)`, File Offsets == RVA)

| Slot | File Offset | Runtime VA (unslid) | Exact Length | Swift Builder Xref |
| :--- | :--- | :--- | :--- | :--- |
| `textureSampler_wrapper` | `0x2a17710` | `0x102a17710` | `539` B | `0x10020a0dc` |
| `mod_and_wrapper` | `0x2a17930` | `0x102a17930` | `596` B | `0x10020a110` |
| `effect_fragment_wrapper` | `0x2a17d60` | `0x102a17d60` | `318` B | `0x10020a26c` |
| `textureSampler_direct` | `0x2a183a0` | `0x102a183a0` | `361` B | `0x10020b0e0` |
| `mod_and_direct` | `0x2a186a0` | `0x102a186a0` | `504` B | `0x10020b148` |
| `effect_fragment_direct` | `0x2a18910` | `0x102a18910` | `316` B | `0x10020b1b0` |

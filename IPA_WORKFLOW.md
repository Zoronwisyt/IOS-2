# Universal IPA Breakdown & Coding Workflow

A repeatable workflow for unpacking an iOS `.ipa`, mapping its internals with **Graphify**, storing findings in **Obsidian**, and shipping improvements with universal coding skills.

---

## 1. Universal IPA Breakdown (When Needed)

If you have an `.ipa` file in the workspace, unpack and inspect it before writing any code:

1. **Unpack the `.ipa`** (an `.ipa` is a ZIP archive):
   ```powershell
   Expand-Archive -Path ".\App.ipa" -DestinationPath ".\ipa_unpacked" -Force
   ```
   Locate the app bundle at `.\ipa_unpacked\Payload\<AppName>.app\`.

2. **Inspect Bundle Metadata & Structure**:
   - `Info.plist` — bundle ID, version, minimum OS, URL schemes, permissions
   - `embedded.mobileprovision` / entitlements — capabilities and app groups
   - `Frameworks/` — embedded dynamic libraries and third-party SDKs
   - `PlugIns/` — app extensions (widgets, share extensions, etc.)

3. **Analyze the Mach-O Binary** (use `ios-reverse-engineering` and `reverse-engineer-anything` skills):
   - Architecture & linked dylibs (`otool -L` / `lipo -info`)
   - Objective-C / Swift class & symbol dumps (`dsdump`, `class-dump`, `nm`, `strings`)
   - Decompile/disassemble target functions in IDA, Ghidra, or Binary Ninja

---

## 2. Graphify — Discovery & Architecture Mapping

Use **Graphify** to map the unpacked codebase, decompiled headers, and docs into a queryable knowledge graph:

```powershell
/graphify . --obsidian --obsidian-dir "./obsidian"
```

- **Query before grepping**:
  - `/graphify query "<question>"` — broad BFS context across code and docs
  - `/graphify path "<ModuleA>" "<ModuleB>"` — trace relationships between components
  - `/graphify explain "<Symbol>"` — plain-language summary of a node
- **Incremental updates** after adding new dumps or notes:
  - `/graphify . --update --obsidian --obsidian-dir "./obsidian"`

---

## 3. Obsidian — Persistent Storage Brain

Keep all reverse-engineering findings, architecture notes, and enhancement plans in `obsidian/`:

- `obsidian/README.md` — Vault entry point
- `obsidian/Graphify Index.md` — Links to `graphify-out/GRAPH_REPORT.md`, `graph.html`, and `graph.json`
- `obsidian/Notes/` — Store class layouts, verified offsets (with build numbers), UI/UX improvement specs, and patch logs

Use `obsidian-markdown` and `json-canvas` skills when structuring vault notes and visual architecture maps.

---

## 4. Universal Coding Enhancement Skills

Once the target area is mapped in Graphify and documented in Obsidian, use these skills to build cleanly:

- **Planning & Alignment**: `grill-me` / `grilling` to stress-test design decisions before coding
- **Implementation & Quality**: `ponytail` (and `ponytail-review`, `ponytail-debt`) for lean, auditable changes without leftover stubs
- **UI/UX Polish**: `impeccable` for interface, layout, and interaction quality
- **Debugging & Verification**: `diagnosing-bugs` and `tdd` for root-cause isolation and test-first verification
- **Agent & Repo Hygiene**: `ecc` workflows and `writing-for-agents` for consistent conventions

---

## 5. GitHub macOS Actions Build Pipeline

When developing on Windows without a local macOS Xcode/iOS SDK, use GitHub Actions (`macos-15` runners) in this repository to compile ARM64 iOS `.dylib` tweaks cleanly:

- **Repository**: https://github.com/Zoronwisyt/IOS-2
- **Workflow**: `.github/workflows/build-amimportfix.yml` (compiles `tweak/AMImportFix/AMImportFix.m` via `xcrun -sdk iphoneos clang -arch arm64 -dynamiclib`, ad-hoc signs with `codesign`, and uploads `AMImportFix-dylib`).
- **Download & Inject**:
  ```powershell
  gh run download --repo Zoronwisyt/IOS-2 -n AMImportFix-dylib -D tweak\AMImportFix\build
  python tools\patch_engine.py
  ```
  `tools\patch_engine.py` automatically copies `tweak\AMImportFix\build\AMImportFix.dylib` into `AlightMotion.app/Frameworks/`, injects `LC_LOAD_DYLIB @rpath/AMImportFix.dylib` into the Mach-O header, applies all binary + `Info.plist` patches, and repacks `AlightMotion_6.2.60_EngineFix.ipa`.

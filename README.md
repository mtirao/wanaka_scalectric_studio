# Scalextric Advance Studio

Native universal **macOS**, **iPadOS**, and **iOS** app for designing, validating, and previewing **Scalextric Advance (SCX 1:32 digital)** slot car circuits in **3D** and **1:1 AR**.

## Features

- **Authentic Scalextric Advance (SCX 1:32) Geometry (`TrackEngine`)**
  - Exact 156 mm track width, 78 mm slot spacing, 360 / 180 / 90 mm straights, and flush concentric curves (R1 136 mm, R2 292 mm, R3 448 mm, R4 604 mm).
  - Full Advance digital catalog: Power Base (`E10289`), Bluetooth Connect Track (`E10292`), Single & Double (`E10288`) Lane Changers, Curved R2 Lane Changer, Chicane, Pit Lane Entry/Box/Exit (`E10291`), and ±36 mm Bridge Ramps.
- **3D Studio Viewport (macOS, iPadOS, iOS)**
  - Procedural `RealityKit` 3D meshes with metallic conductor rails, FIA apex curbs, digital lane-change markings, automatic bridge pillars, room footprint mat, ghost next-piece preview, and two animated 1:32 GT slot cars that switch lanes and pit.
- **Live AR Room Preview (iPhone & iPad)**
  - `ARKit` horizontal surface scanning to project your exact **1:1 physical-scale** circuit onto your floor (or **1:4 tabletop** scale) with live racing slot cars.
- **2D CAD Blueprint & Loop-Closure Solver**
  - Top-down metric schematic, live gap/angle closure diagnostics, bounded Auto-Close suggestions (1–3 pieces), overpass clearance validation (≥ 68 mm), Advance digital checklist, and Bill of Materials vs. personal box inventory.

## Opening & Running in Xcode

```bash
open ScalextricAdvanceStudio.xcodeproj
```

- **Mac:** Select the **My Mac** run destination and press `⌘R`.
- **iPhone / iPad (for 3D + AR):** Connect your iPhone or iPad, select it as the run destination, set your Apple Developer Team in Signing & Capabilities, and press `⌘R`.

## Running Geometry Unit Tests

```bash
swift test --package-path Packages/TrackEngine
```

## Regenerating the Xcode Project

If you add or remove files, regenerate `ScalextricAdvanceStudio.xcodeproj` with [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
xcodegen generate
```

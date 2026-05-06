# HorosROIImport

A [Horos](https://horosproject.org) plugin that imports OsiriX `.rois_series` files and automatically reloads them each time the series is opened.

## Background

OsiriX stores ROI annotations in a proprietary **NeXT/Apple typedstream** binary format (`.rois_series` files). Horos, while forked from OsiriX, cannot natively load these files because its internal `ROI.initWithCoder:` diverged from the OsiriX serialisation format over time. This plugin bridges that gap.

## Features

- **Import** any OsiriX `.rois_series` file into the active Horos viewer via **Plugins → Import OsiriX ROI Series…**
- **Auto-reload** — on first import the source file is cached; every subsequent time you open that DICOM series in Horos, ROIs appear automatically without any user action
- Handles **multiple OsiriX versions** — the field count per ROI changed across OsiriX releases; the plugin auto-detects the correct count (observed: 36 fields for version ~11, 49 fields for version ~20)
- Supports series with **any number of slices and movie frames**

## How It Works

### Typedstream decoding

OsiriX `.rois_series` files are NeXT typedstream archives (`NSArchiver`/`NSUnarchiver`), not the modern `NSKeyedArchiver` format. The root object is:

```
NSArray [movieFrame]
  NSArray [sliceIndex]
    NSArray [roiIndex]
      ROI object
```

Each `ROI` object encodes all fields as **boxed objects** (`NSNumber`, `NSString`, `NSArray`) — never raw `encodeValueOfObjCType:at:`. The field order (verified empirically against real files):

| # | Type | Field |
|---|------|-------|
| 0 | NSArray | points (each a MyPoint encoded as `NSStringFromPoint`) |
| 1 | NSString | rect (`NSStringFromRect`) |
| 2 | NSNumber\<short\> | ROI type (maps to Horos `ToolMode`) |
| 3 | NSNumber\<long\> | mode |
| 4 | NSNumber\<float\> | thickness |
| 5 | NSNumber\<BOOL\> | fill |
| 6 | NSNumber\<BOOL\> | closed |
| 7–9 | NSNumber\<ushort\> | color R, G, B (0–65535) |
| 10 | NSString | name |
| 11 | NSString | comments |
| 12 | NSNumber\<double\> | pixelSpacingX |
| 13 | NSString | imageOrigin (`NSStringFromPoint`) |
| 14 | NSNumber\<double\> | pixelSpacingY |
| 15 | NSArray | zPositions |
| 16… | various | version-specific statistics — discarded |

Because the total field count varies by OsiriX version, the plugin tries counts from 16 to 60 and uses the first that decodes without an `NSUnarchiver` consistency exception.

### Proxy classes

Two lightweight proxy classes intercept deserialization:

- **`OsiriXMyPointProxy`** — registered as `"MyPoint"` with `NSUnarchiver`; decodes one `NSString` and parses it with `NSPointFromString()`
- **`OsiriXROIProxy`** — registered as `"ROI"`; reads the 16 known fields plus `(fieldCount − 16)` trailing fields that are discarded

Both substitutions are immediately **restored to identity** after decoding so Horos' own `NSUnarchiver` usage is unaffected.

### ROI construction

Each proxy is translated to a native Horos `ROI` object:

- Pixel spacing and image origin are taken from the corresponding `DCMPix` in `pixList` (guarantees exact match with the current series)
- `roi.pix` and `roi.curView` are set so Horos considers the ROI fully initialised
- The bounding rect is computed directly from the point coordinates (avoids calling `[roi recompute]` which requires loaded pixel data)
- Color is applied via `[roi setNSColor:globally:NO]`

### Persistence

Horos' native `saveROI:` mechanism (DICOM Presentation State companion files) is unreliable across series — it works for some and writes zero files for others. The plugin uses a **sidecar cache** instead:

1. On first import, the `.rois_series` file is copied to  
   `~/Library/Application Support/Horos/ROIImportCache/<hash>.rois_series`  
   where `<hash>` is a stable FNV-1a 64-bit hash of the DICOM folder path.

2. In `initPlugin`, the plugin registers a `NSWindowDidBecomeMainNotification` observer (stored strongly — essential, as ARC releases unretained observer tokens silently).

3. When any viewer window becomes main, the plugin checks whether a cache file exists for that series **and** the viewer currently has zero ROIs. If both are true, it auto-imports silently.

`saveROI:curMovieIndex` is also called as a best-effort supplement (creates DICOM companions when the series supports it).

## Requirements

- **Horos** (x86_64 build, runs under Rosetta on Apple Silicon)
- **Xcode** with macOS SDK
- `HOROS_FRAMEWORK_PATH` pointing to `/Applications/Horos.app/Contents/Frameworks`

## Building

```bash
xcodebuild -project HorosROIImport.xcodeproj \
           -target HorosROIImport \
           -configuration Release \
           HOROS_FRAMEWORK_PATH=/Applications/Horos.app/Contents/Frameworks \
           build
```

## Installation

```bash
cp -R build/Release/HorosROIImport.horosplugin \
      ~/Library/Application\ Support/Horos/PlugIns/
```

Restart Horos. The menu item **Plugins → Import OsiriX ROI Series…** will appear.

## Usage

1. Open a DICOM series in Horos
2. **Plugins → Import OsiriX ROI Series…** — select the `.rois_series` file
3. ROIs appear immediately and are cached for that series
4. On every subsequent open of the same series, ROIs load automatically

## Known Limitations

- For some series, Horos' `saveROI:` creates DICOM companion files for all but the last 1–2 annotated slices. The sidecar cache mechanism fully covers this gap by re-importing on each open.
- The `existingROIs > 0` guard prevents auto-import when a series already has ROIs drawn manually in Horos. If you need to overlay imported ROIs on top of existing ones, use the menu action directly.

## License

LGPL v3 — consistent with the Horos Project license.

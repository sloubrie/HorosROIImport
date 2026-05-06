#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

// Set this before calling NSUnarchiver. The proxy reads exactly this many
// object fields per ROI — the correct value is auto-detected by trying
// counts from 16 upward until the first one that decodes without exception.
extern int OsiriXROI_fieldCount;

// ---------------------------------------------------------------------------
// OsiriXMyPointProxy
// Registered as "MyPoint". OsiriX stores coordinates as NSStringFromPoint().
// ---------------------------------------------------------------------------
@interface OsiriXMyPointProxy : NSObject <NSCoding>
@property (nonatomic, assign) float x;
@property (nonatomic, assign) float y;
@end

// ---------------------------------------------------------------------------
// OsiriXROIProxy
// Registered as "ROI". Reads OsiriXROI_fieldCount object fields.
//
// Verified field order (first 16 always present regardless of version):
//   0  NSArray            points  (OsiriXMyPointProxy elements)
//   1  NSString           rect    (NSStringFromRect)
//   2  NSNumber<short>    type
//   3  NSNumber<long>     mode
//   4  NSNumber<float>    thickness
//   5  NSNumber<BOOL>     fill
//   6  NSNumber<BOOL>     closed
//   7  NSNumber<ushort>   color.red
//   8  NSNumber<ushort>   color.green
//   9  NSNumber<ushort>   color.blue
//  10  NSString           name
//  11  NSString           comments
//  12  NSNumber<double>   pixelSpacingX
//  13  NSString           imageOrigin  (NSStringFromPoint)
//  14  NSNumber<double>   pixelSpacingY
//  15  NSArray            zPositions
//  16…(fieldCount-1)  version-specific extra fields — discarded
// ---------------------------------------------------------------------------
@interface OsiriXROIProxy : NSObject <NSCoding>

@property (nonatomic, assign) short          type;
@property (nonatomic, assign) float          thickness;
@property (nonatomic, assign) unsigned short colorRed;
@property (nonatomic, assign) unsigned short colorGreen;
@property (nonatomic, assign) unsigned short colorBlue;
@property (nonatomic, copy)   NSString      *name;
@property (nonatomic, assign) double         pixelSpacingX;
@property (nonatomic, assign) double         pixelSpacingY;
@property (nonatomic, assign) NSPoint        imageOrigin;
@property (nonatomic, strong) NSMutableArray *points;   // OsiriXMyPointProxy

- (NSColor *)nsColor;

@end

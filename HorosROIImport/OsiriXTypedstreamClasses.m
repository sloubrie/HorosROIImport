#import "OsiriXTypedstreamClasses.h"

int OsiriXROI_fieldCount = 36; // overwritten by auto-detection before each decode


// ---------------------------------------------------------------------------
// OsiriXMyPointProxy
// ---------------------------------------------------------------------------

@implementation OsiriXMyPointProxy

- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super init];
    if (!self) return nil;
    NSString *s = [coder decodeObject]; // NSStringFromPoint("{x, y}")
    NSPoint pt  = NSPointFromString(s);
    _x = pt.x;
    _y = pt.y;
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:NSStringFromPoint(NSMakePoint(_x, _y))];
}

@end


// ---------------------------------------------------------------------------
// OsiriXROIProxy
// ---------------------------------------------------------------------------

@implementation OsiriXROIProxy

- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super init];
    if (!self) return nil;

    //  0. points
    id pts = [coder decodeObject];
    _points = [pts isKindOfClass:[NSArray class]] ? [pts mutableCopy]
                                                  : [NSMutableArray array];

    //  1. rect string — discard
    [coder decodeObject];

    //  2. type
    _type = [[coder decodeObject] shortValue];

    //  3. mode — discard
    [coder decodeObject];

    //  4. thickness
    _thickness = [[coder decodeObject] floatValue];

    //  5–6. fill, closed — discard
    [coder decodeObject];
    [coder decodeObject];

    //  7–9. color components (0–65535)
    _colorRed   = [[coder decodeObject] unsignedShortValue];
    _colorGreen = [[coder decodeObject] unsignedShortValue];
    _colorBlue  = [[coder decodeObject] unsignedShortValue];

    // 10. name
    _name = [[coder decodeObject] copy];

    // 11. comments — discard
    [coder decodeObject];

    // 12. pixelSpacingX
    _pixelSpacingX = [[coder decodeObject] doubleValue];

    // 13. imageOrigin (NSStringFromPoint)
    _imageOrigin = NSPointFromString([coder decodeObject]);

    // 14. pixelSpacingY
    _pixelSpacingY = [[coder decodeObject] doubleValue];

    // 15. zPositions — discard
    [coder decodeObject];

    // 16…(fieldCount-1). Version-specific trailing fields — discard
    for (int i = 16; i < OsiriXROI_fieldCount; i++) {
        [coder decodeObject];
    }

    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:_points];
    [coder encodeObject:NSStringFromRect(NSZeroRect)];
    [coder encodeObject:@(_type)];
    [coder encodeObject:@0];
    [coder encodeObject:@(_thickness)];
    [coder encodeObject:@NO];
    [coder encodeObject:@NO];
    [coder encodeObject:@(_colorRed)];
    [coder encodeObject:@(_colorGreen)];
    [coder encodeObject:@(_colorBlue)];
    [coder encodeObject:_name ?: @""];
    [coder encodeObject:@""];
    [coder encodeObject:@(_pixelSpacingX)];
    [coder encodeObject:NSStringFromPoint(_imageOrigin)];
    [coder encodeObject:@(_pixelSpacingY)];
    [coder encodeObject:@[]];
}

- (NSColor *)nsColor {
    return [NSColor colorWithCalibratedRed:_colorRed   / 65535.0
                                     green:_colorGreen / 65535.0
                                      blue:_colorBlue  / 65535.0
                                     alpha:1.0];
}

@end

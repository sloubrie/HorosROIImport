#import "HorosROIImportPlugin.h"
#import "OsiriXTypedstreamClasses.h"
#import <Horos/ViewerController.h>
#import <Horos/ROI.h>
#import <Horos/MyPoint.h>
#import <Horos/DCMPix.h>

// Cache folder inside ~/Library/Application Support/Horos/
static NSString * const kCacheFolder = @"ROIImportCache";

@implementation HorosROIImportPlugin {
    id _windowObserver; // MUST be retained — ARC releases it otherwise
}

// ---------------------------------------------------------------------------
// Plugin lifecycle
// ---------------------------------------------------------------------------
- (void)initPlugin {

    // Watch for any viewer becoming main.
    // The returned token MUST be stored — if released, the block never fires.
    _windowObserver = [[NSNotificationCenter defaultCenter]
        addObserverForName:NSWindowDidBecomeMainNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
            [self handleWindowBecameMain:note.object];
        }];
}

- (void)handleWindowBecameMain:(NSWindow *)window {
    ViewerController *vc = [ViewerController frontMostDisplayed2DViewer];
    if (!vc || vc.window != window) return;

    NSString *key = [self seriesKeyForViewer:vc];
    if (!key) return;

    NSString *cachePath = [self cachePathForKey:key];
    if (![[NSFileManager defaultManager] fileExistsAtPath:cachePath]) return;

    // Only auto-import if the series currently has no ROIs.
    // This is the sole guard — no session-level "already done" set, because
    // closing a viewer destroys its ROIs and the series needs re-import on reopen.
    NSUInteger existingROIs = 0;
    for (NSMutableArray *s in [vc roiList]) existingROIs += s.count;
    if (existingROIs > 0) return;

    NSLog(@"[HorosROIImport] auto-importing from %@", cachePath.lastPathComponent);
    [self importFileAtURL:[NSURL fileURLWithPath:cachePath] intoViewer:vc];
}


// ---------------------------------------------------------------------------
// Menu action
// ---------------------------------------------------------------------------
- (long)filterImage:(NSString *)menuName {
    if (!viewerController) {
        [self alert:@"No active viewer"
             detail:@"Open a DICOM series before importing ROIs."];
        return 0;
    }

    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.title                   = @"Select OsiriX ROI Series file";
    panel.canChooseDirectories    = NO;
    panel.allowsMultipleSelection = NO;
    if ([panel runModal] != NSModalResponseOK) return 0;

    NSURL *url = panel.URLs.firstObject;

    NSInteger count = [self importFileAtURL:url intoViewer:viewerController];
    if (count < 0) return -1;

    // Cache the source file so it auto-imports on next session open
    NSString *key = [self seriesKeyForViewer:viewerController];
    if (key) {
        NSString *cachePath = [self cachePathForKey:key];
        NSError *err = nil;
        NSFileManager *fm = [NSFileManager defaultManager];
        if ([fm fileExistsAtPath:cachePath]) [fm removeItemAtPath:cachePath error:nil];
        BOOL ok = [fm copyItemAtPath:url.path toPath:cachePath error:&err];
        NSLog(@"[HorosROIImport] cached %@ → %@ (%@)",
              url.lastPathComponent, cachePath, ok ? @"ok" : err.localizedDescription);
        // (no session-level tracking needed — existingROIs guard is sufficient)
    }

    // Best-effort Horos native persistence (companion DICOMs) — may not work
    // for all series, but is harmless when it does
    [viewerController saveROI:[viewerController curMovieIndex]];

    return 0;
}


// ---------------------------------------------------------------------------
// Core import
// ---------------------------------------------------------------------------
- (NSInteger)importFileAtURL:(NSURL *)url intoViewer:(ViewerController *)vc {
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (!data) { [self alert:@"Cannot read file" detail:url.path]; return -1; }

    [NSUnarchiver decodeClassName:@"ROI"     asClassName:@"OsiriXROIProxy"];
    [NSUnarchiver decodeClassName:@"MyPoint" asClassName:@"OsiriXMyPointProxy"];
    NSArray *decoded = nil;
    int detectedCount = -1;
    for (int n = 16; n <= 60; n++) {
        OsiriXROI_fieldCount = n;
        @try { id r=[NSUnarchiver unarchiveObjectWithData:data]; if(r){decoded=r;detectedCount=n;} }
        @catch (...) {}
        if (decoded) break;
    }
    [NSUnarchiver decodeClassName:@"ROI"     asClassName:@"ROI"];
    [NSUnarchiver decodeClassName:@"MyPoint" asClassName:@"MyPoint"];

    if (!decoded) {
        [self alert:@"Unrecognized .rois_series format" detail:nil];
        return -1;
    }

    NSArray *frame0 = [decoded firstObject];
    if (![frame0 isKindOfClass:[NSArray class]]) frame0 = decoded;

    NSMutableArray *roiList = [vc roiList];
    NSMutableArray *pixList = [vc pixList];
    NSUInteger maxSlice = roiList.count;

    [vc.roiLock lock];
    NSInteger total = 0;
    NSUInteger sliceIdx = 0;
    for (id sliceEntry in frame0) {
        if (sliceIdx >= maxSlice) break;
        if (![sliceEntry isKindOfClass:[NSArray class]]) { sliceIdx++; continue; }
        DCMPix *pix = sliceIdx < pixList.count ? pixList[sliceIdx] : nil;
        for (id obj in (NSArray *)sliceEntry) {
            if (![obj isKindOfClass:[OsiriXROIProxy class]]) continue;
            ROI *roi = [self horosROIFromProxy:(OsiriXROIProxy *)obj pix:pix viewer:vc];
            if (!roi) continue;
            [roiList[sliceIdx] addObject:roi];
            total++;
        }
        sliceIdx++;
    }
    [vc.roiLock unlock];

    [vc needsDisplayUpdate];
    NSLog(@"[HorosROIImport] %@: field=%d injected=%ld", url.lastPathComponent, detectedCount, (long)total);
    return total;
}


// ---------------------------------------------------------------------------
// Convert OsiriXROIProxy → Horos ROI
// ---------------------------------------------------------------------------
- (ROI *)horosROIFromProxy:(OsiriXROIProxy *)proxy pix:(DCMPix *)pix viewer:(ViewerController *)vc {
    float   psX    = pix ? (float)pix.pixelSpacingX : (float)proxy.pixelSpacingX;
    float   psY    = pix ? (float)pix.pixelSpacingY : (float)proxy.pixelSpacingY;
    NSPoint origin = pix ? NSMakePoint(pix.originX, pix.originY) : proxy.imageOrigin;

    ROI *roi = [[ROI alloc] initWithType:(ToolMode)proxy.type :psX :psY :origin];
    roi.name      = proxy.name.length ? proxy.name : @"Imported ROI";
    roi.thickness = proxy.thickness > 0 ? proxy.thickness : 1.0f;
    [roi setNSColor:[proxy nsColor] globally:NO];
    roi.pix     = pix;
    roi.curView = [vc imageView];

    NSMutableArray *pts = [NSMutableArray arrayWithCapacity:proxy.points.count];
    for (OsiriXMyPointProxy *p in proxy.points)
        [pts addObject:[MyPoint point:NSMakePoint(p.x, p.y)]];
    roi.points = pts;

    if (pts.count > 0) {
        float minX=1e9f,maxX=-1e9f,minY=1e9f,maxY=-1e9f;
        for (MyPoint *mp in pts) {
            NSPoint p=mp.point;
            if(p.x<minX)minX=p.x; if(p.x>maxX)maxX=p.x;
            if(p.y<minY)minY=p.y; if(p.y>maxY)maxY=p.y;
        }
        roi.rect = NSMakeRect(minX,minY,maxX-minX,maxY-minY);
    }
    return roi;
}


// ---------------------------------------------------------------------------
// Cache path helpers
// ---------------------------------------------------------------------------

// Key = stable hash of the DICOM folder path, so the same series always maps
// to the same cache file regardless of which .rois_series file was imported.
- (NSString *)seriesKeyForViewer:(ViewerController *)vc {
    NSMutableArray *fl = [vc fileList];
    if (!fl.count) return nil;
    id first = fl[0];
    if (![first respondsToSelector:@selector(valueForKey:)]) return nil;
    NSString *path = [first valueForKey:@"completePathResolved"];
    if (!path) return nil;
    NSString *folder = [path stringByDeletingLastPathComponent];
    // FNV-1a 64-bit hash — stable, no Foundation dependency
    uint64_t hash = 14695981039346656037ULL;
    for (NSUInteger i = 0; i < folder.length; i++) {
        hash ^= (uint64_t)[folder characterAtIndex:i];
        hash *= 1099511628211ULL;
    }
    return [NSString stringWithFormat:@"%016llx", hash];
}

- (NSString *)cachePathForKey:(NSString *)key {
    NSString *support = [@"~/Library/Application Support/Horos" stringByExpandingTildeInPath];
    NSString *dir = [support stringByAppendingPathComponent:kCacheFolder];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    return [[dir stringByAppendingPathComponent:key] stringByAppendingPathExtension:@"rois_series"];
}


// ---------------------------------------------------------------------------
- (void)alert:(NSString *)title detail:(NSString *)detail {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSAlert *a=[[NSAlert alloc]init];
        a.alertStyle=NSAlertStyleCritical;
        a.messageText=title;
        a.informativeText=detail?:@"";
        [a runModal];
    });
}

@end

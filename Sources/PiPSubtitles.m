#import <CoreVideo/CoreVideo.h>
#import <UIKit/UIKit.h>
#import <CoreImage/CoreImage.h>
#import <VideoToolbox/VideoToolbox.h>
#import <objc/message.h>
#import <objc/runtime.h>

// In picture in picture, VLCKit draws the subtitles into each video frame with
// Core Image on the GPU, which iOS denies to apps in the background: the small
// window had no subtitles. This replaces that one method with plain CPU
// blending of the subtitle's rectangle. (Core Image's own CPU mode works, but
// stops the video for seconds on first use.)
// Does nothing if a later VLCKit changes these classes.

/// Same layout as VLC's vout_display_place_t.
typedef struct { int x, y; unsigned width, height; } Place;

/// One subtitle image, scaled and converted to the colours of the frame.
/// Samples are premultiplied, 8.8 fixed point.
@interface OPTHOverlay : NSObject {
@public
    size_t x, y, width, height;     // in frame pixels, from the top, all even
    NSMutableData *alpha, *first;   // per pixel; first is Y, or B G R
    NSMutableData *halfAlpha, *chroma;  // per 2x2 block; Cb Cr
}
@end
@implementation OPTHOverlay
@end

@interface OPTHPiPState : NSObject {
@public
    NSArray *regions;
    Place place;
    CGSize display;
    size_t width, height;
    OSType format;
    NSArray<OPTHOverlay *> *overlays;
    CVPixelBufferPoolRef pool;
}
@end
@implementation OPTHPiPState
- (void)dealloc { CVPixelBufferPoolRelease(pool); }
@end

static BOOL isSupported(OSType f) {
    return f == kCVPixelFormatType_32BGRA
        || f == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange || f == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        || f == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange || f == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange;
}

static BOOL isTenBit(OSType f) {
    return f == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange || f == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange;
}

static uint16_t clamp16(float v) { return v <= 0 ? 0 : v >= 65535 ? 65535 : (uint16_t)(v + 0.5f); }

/// `frame` is where the subtitle goes, in frame pixels from the top left.
static OPTHOverlay *makeOverlay(CGImageRef image, CGFloat opacity, CGRect frame, CVPixelBufferRef buffer) {
    size_t W = CVPixelBufferGetWidth(buffer) & ~(size_t)1, H = CVPixelBufferGetHeight(buffer) & ~(size_t)1;
    CGRect visible = CGRectIntersection(CGRectIntegral(frame), CGRectMake(0, 0, W, H));
    if (!image || CGRectIsEmpty(visible)) return nil;
    size_t left = (size_t)CGRectGetMinX(visible) & ~(size_t)1, top = (size_t)CGRectGetMinY(visible) & ~(size_t)1;
    size_t w = ((size_t)CGRectGetMaxX(visible) - left + 1) & ~(size_t)1, h = ((size_t)CGRectGetMaxY(visible) - top + 1) & ~(size_t)1;

    NSMutableData *pixels = [NSMutableData dataWithLength:w * h * 4];
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels.mutableBytes, w, h, 8, w * 4, rgb,
        (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(rgb);
    if (!context) return nil;
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    CGContextSetAlpha(context, opacity);
    CGContextDrawImage(context, CGRectMake(CGRectGetMinX(frame) - left, h - (CGRectGetMaxY(frame) - top),
                                           CGRectGetWidth(frame), CGRectGetHeight(frame)), image);
    CGContextRelease(context);

    OPTHOverlay *o = [OPTHOverlay new];
    o->x = left; o->y = top; o->width = w; o->height = h;
    o->alpha = [NSMutableData dataWithLength:w * h];
    const uint8_t *p = pixels.bytes;        // B G R A
    uint8_t *a = o->alpha.mutableBytes;
    for (size_t i = 0; i < w * h; i++) a[i] = p[i * 4 + 3];

    OSType format = CVPixelBufferGetPixelFormatType(buffer);
    if (format == kCVPixelFormatType_32BGRA) {
        o->first = [NSMutableData dataWithLength:w * h * 3 * 2];
        uint16_t *out = o->first.mutableBytes;
        for (size_t i = 0; i < w * h; i++)
            for (int c = 0; c < 3; c++) out[i * 3 + c] = (uint16_t)(p[i * 4 + c] << 8);
        return o;
    }

    BOOL full = format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange || format == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange;
    CFTypeRef matrix = CVBufferCopyAttachment(buffer, kCVImageBufferYCbCrMatrixKey, NULL);
    BOOL sd = matrix ? CFEqual(matrix, kCVImageBufferYCbCrMatrix_ITU_R_601_4) : H < 720;
    if (matrix) CFRelease(matrix);
    const float kr = sd ? 0.299f : 0.2126f, kb = sd ? 0.114f : 0.0722f, kg = 1 - kr - kb;
    const float black = full ? 0 : 16 * 256 / 255.f;                // times alpha
    const float lumaScale = (full ? 255 : 219) * 256 / 255.f;       // times 0...255
    const float chromaScale = (full ? 255 : 224) * 256 / 255.f;
    const float grey = 128 * 256 / 255.f;

    o->first = [NSMutableData dataWithLength:w * h * 2];
    o->halfAlpha = [NSMutableData dataWithLength:w * h / 4];
    o->chroma = [NSMutableData dataWithLength:w * h / 4 * 2 * 2];
    uint16_t *luma = o->first.mutableBytes, *chroma = o->chroma.mutableBytes;
    uint8_t *half = o->halfAlpha.mutableBytes;
    for (size_t i = 0; i < w * h; i++)
        luma[i] = clamp16(black * p[i * 4 + 3] + lumaScale * (kb * p[i * 4] + kg * p[i * 4 + 1] + kr * p[i * 4 + 2]));
    for (size_t row = 0; row < h; row += 2) {
        for (size_t col = 0; col < w; col += 2) {
            const uint8_t *q = p + (row * w + col) * 4, *r = q + w * 4;
            float s[4];
            for (int c = 0; c < 4; c++) s[c] = (q[c] + q[c + 4] + r[c] + r[c + 4]) / 4.f;
            float l = kb * s[0] + kg * s[1] + kr * s[2];
            size_t i = row / 2 * (w / 2) + col / 2;
            half[i] = (uint8_t)(s[3] + 0.5f);
            chroma[i * 2] = clamp16(grey * s[3] + chromaScale * (s[0] - l) / (2 * (1 - kb)));
            chroma[i * 2 + 1] = clamp16(grey * s[3] + chromaScale * (s[2] - l) / (2 * (1 - kr)));
        }
    }
    return o;
}

/// Blends `channels` samples per alpha value, into pixels of `step` samples.
static void blend(uint8_t *base, size_t rowBytes, BOOL tenBit, size_t x, size_t y, size_t w, size_t h,
                  const uint8_t *alpha, const uint16_t *source, int channels, int step) {
    for (size_t row = 0; row < h; row++, alpha += w, source += w * channels) {
        uint8_t *line = base + (y + row) * rowBytes;
        for (size_t col = 0; col < w; col++) {
            uint32_t keep = 255 - alpha[col];
            if (keep == 255) continue;
            for (int c = 0; c < channels; c++) {
                size_t at = (x + col) * step + c;
                uint32_t old = tenBit ? ((uint16_t *)line)[at] : (uint32_t)line[at] << 8;
                uint32_t new = old * keep / 255 + source[col * channels + c];
                if (tenBit) ((uint16_t *)line)[at] = (uint16_t)(MIN(new, 65535u) & 0xFFC0);
                else line[at] = (uint8_t)(MIN(new + 128, 65535u) >> 8);
            }
        }
    }
}

static void copyPlane(const uint8_t *from, size_t fromRow, uint8_t *to, size_t toRow, size_t height) {
    if (fromRow == toRow) { memcpy(to, from, toRow * height); return; }
    for (size_t row = 0; row < height; row++) memcpy(to + row * toRow, from + row * fromRow, MIN(fromRow, toRow));
}

static CVPixelBufferRef newFrame(OPTHPiPState *state) {
    if (!state->pool) {
        NSDictionary *attributes = @{
            (id)kCVPixelBufferPixelFormatTypeKey: @(state->format),
            (id)kCVPixelBufferWidthKey: @(state->width),
            (id)kCVPixelBufferHeightKey: @(state->height),
            (id)kCVPixelBufferIOSurfacePropertiesKey: @{},
            (id)kCVPixelBufferMetalCompatibilityKey: @YES,
        };
        if (CVPixelBufferPoolCreate(NULL, NULL, (__bridge CFDictionaryRef)attributes, &state->pool) != kCVReturnSuccess) return NULL;
    }
    CVPixelBufferRef made = NULL;
    return CVPixelBufferPoolCreatePixelBuffer(NULL, state->pool, &made) == kCVReturnSuccess ? made : NULL;
}

/// A new frame with the subtitles on it (the caller releases it), or NULL.
static CVPixelBufferRef composite(id self, SEL command, id subpicture, CVPixelBufferRef buffer, const Place *place, CGSize display) {
    if (!buffer || !subpicture || !place->width || !place->height) return NULL;
    OSType format = CVPixelBufferGetPixelFormatType(buffer);
    NSArray *regions = ((NSArray *(*)(id, SEL))objc_msgSend)(subpicture, NSSelectorFromString(@"regions"));
    if (!regions.count || !isSupported(format)) return NULL;

    static char key;
    OPTHPiPState *state = objc_getAssociatedObject(self, &key);
    if (!state) {
        state = [OPTHPiPState new];
        objc_setAssociatedObject(self, &key, state, OBJC_ASSOCIATION_RETAIN);
    }
    size_t width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer);
    BOOL sameFrame = state->format == format && state->width == width && state->height == height;
    if (!sameFrame) {
        CVPixelBufferPoolRelease(state->pool);
        state->pool = NULL;
        state->format = format; state->width = width; state->height = height;
    }
    // A subtitle stays for many frames: convert it only once.
    if (!sameFrame || state->regions != regions || memcmp(&state->place, place, sizeof(Place)) || !CGSizeEqualToSize(state->display, display)) {
        NSMutableArray *overlays = [NSMutableArray array];
        CGFloat sx = (CGFloat)width / place->width, sy = (CGFloat)height / place->height;
        for (id region in regions) {
            // Measured from the bottom of the display.
            CGRect r = ((CGRect (*)(id, SEL))objc_msgSend)(region, NSSelectorFromString(@"backingFrame"));
            CGFloat top = display.height - CGRectGetMaxY(r) - place->y;
            CGRect frame = CGRectMake((CGRectGetMinX(r) - place->x) * sx, top * sy, CGRectGetWidth(r) * sx, CGRectGetHeight(r) * sy);
            // Keep it on the picture: it may have been in a black bar.
            frame.origin.x = MAX(0, MIN(CGRectGetMinX(frame), width - CGRectGetWidth(frame)));
            frame.origin.y = MAX(0, MIN(CGRectGetMinY(frame), height - CGRectGetHeight(frame)));
            CGImageRef image = ((CGImageRef (*)(id, SEL))objc_msgSend)(region, @selector(image));
            CGFloat opacity = ((CGFloat (*)(id, SEL))objc_msgSend)(region, @selector(alpha));
            OPTHOverlay *overlay = makeOverlay(image, opacity, frame, buffer);
            if (overlay) [overlays addObject:overlay];
        }
        state->regions = regions;
        state->place = *place;
        state->display = display;
        state->overlays = overlays;
    }
    if (!state->overlays.count) return NULL;

    CVPixelBufferRef made = newFrame(state);
    if (!made) return NULL;
    if (CVPixelBufferLockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess) {
        CVPixelBufferRelease(made);
        return NULL;
    }
    if (CVPixelBufferLockBaseAddress(made, 0) != kCVReturnSuccess) {
        CVPixelBufferUnlockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly);
        CVPixelBufferRelease(made);
        return NULL;
    }
    if (format == kCVPixelFormatType_32BGRA) {
        uint8_t *base = CVPixelBufferGetBaseAddress(made);
        size_t row = CVPixelBufferGetBytesPerRow(made);
        copyPlane(CVPixelBufferGetBaseAddress(buffer), CVPixelBufferGetBytesPerRow(buffer), base, row, height);
        for (OPTHOverlay *o in state->overlays)
            blend(base, row, NO, o->x, o->y, o->width, o->height, o->alpha.bytes, o->first.bytes, 3, 4);
    } else {
        BOOL ten = isTenBit(format);
        for (size_t plane = 0; plane < 2; plane++) {
            uint8_t *base = CVPixelBufferGetBaseAddressOfPlane(made, plane);
            size_t row = CVPixelBufferGetBytesPerRowOfPlane(made, plane);
            copyPlane(CVPixelBufferGetBaseAddressOfPlane(buffer, plane), CVPixelBufferGetBytesPerRowOfPlane(buffer, plane),
                      base, row, CVPixelBufferGetHeightOfPlane(buffer, plane));
            for (OPTHOverlay *o in state->overlays) {
                if (plane == 0) blend(base, row, ten, o->x, o->y, o->width, o->height, o->alpha.bytes, o->first.bytes, 1, 1);
                else blend(base, row, ten, o->x / 2, o->y / 2, o->width / 2, o->height / 2, o->halfAlpha.bytes, o->chroma.bytes, 2, 2);
            }
        }
    }
    CVPixelBufferUnlockBaseAddress(made, 0);
    CVPixelBufferUnlockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly);
    CVBufferPropagateAttachments(buffer, made);
    return made;
}

@interface OPTHPiPSubtitles : NSObject
@end

@implementation OPTHPiPSubtitles

+ (void)check {
    const char *out = getenv("FRAMES");
    if (!out) return;
    NSString *folder = @(out);
    Class c = NSClassFromString(@"VLCSubpictureCompositor");
    SEL sel = NSSelectorFromString(@"compositeSubpicture:ontoBuffer:place:displaySize:");
    Method m = class_getInstanceMethod(c, sel);
    typedef CVPixelBufferRef (*Fn)(id, SEL, id, CVPixelBufferRef, const void *, CGSize);
    Fn original = (Fn)method_getImplementation(m);
    __block int calls = 0, made = 0, saved = 0; __block double total = 0, first = 0;
    NSMutableString *log = [NSMutableString string];
    method_setImplementation(m, imp_implementationWithBlock(^CVPixelBufferRef(id self, id sub, CVPixelBufferRef pb, const void *place, CGSize size) {
        double t = CFAbsoluteTimeGetCurrent();
        CVPixelBufferRef r = original(self, sel, sub, pb, place, size);
        double ms = (CFAbsoluteTimeGetCurrent() - t) * 1000;
        calls++;
        OSType f = CFSwapInt32HostToBig(CVPixelBufferGetPixelFormatType(pb));
        if (r) {
            total += ms;
            if (made++ % 40 == 0 && saved < 8) {
                UIImage *image = [UIImage imageWithCGImage:[[CIContext context] createCGImage:[CIImage imageWithCVPixelBuffer:r]
                    fromRect:CGRectMake(0, 0, CVPixelBufferGetWidth(r), CVPixelBufferGetHeight(r))]];
                [UIImagePNGRepresentation(image) writeToFile:[NSString stringWithFormat:@"%@-%d.png", folder, saved++] atomically:YES];
            }
        }
        if (r && made == 1) {
            for (NSNumber *n in @[@(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange), @(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange), @(kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange), @(kCVPixelFormatType_32BGRA)]) {
                CVPixelBufferRef copy = NULL; VTPixelTransferSessionRef x = NULL;
                CVPixelBufferCreate(NULL, CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb), n.unsignedIntValue, (__bridge CFDictionaryRef)@{(id)kCVPixelBufferIOSurfacePropertiesKey: @{}}, &copy);
                VTPixelTransferSessionCreate(NULL, &x);
                VTPixelTransferSessionTransferImage(x, pb, copy);
                CVPixelBufferRef d = original(self, sel, sub, copy, place, size);
                OSType g = CFSwapInt32HostToBig(n.unsignedIntValue);
                [log appendFormat:@"format %.4s -> %@\n", (char *)&g, d ? @"drawn" : @"NULL"];
                if (d) [UIImagePNGRepresentation([UIImage imageWithCGImage:[[CIContext context] createCGImage:[CIImage imageWithCVPixelBuffer:d]
                    fromRect:CGRectMake(0, 0, CVPixelBufferGetWidth(d), CVPixelBufferGetHeight(d))]]) writeToFile:[NSString stringWithFormat:@"%@-fmt-%.4s.png", folder, (char *)&g] atomically:YES];
            }
            t = 0;
        }
        if (made == 1) first = ms;
        if (calls % 20 == 0) {
            [log appendFormat:@"calls %d drawn %d first %.1f avg %.1f ms format %.4s size %zux%zu\n", calls, made, first, made ? total / made : 0, (char *)&f, CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb)];
            [log writeToFile:[folder stringByAppendingString:@".txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }
        return r;
    }));
}

+ (void)load {
    Class region = NSClassFromString(@"VLCSampleBufferSubpictureRegion");
    Method method = class_getInstanceMethod(NSClassFromString(@"VLCSubpictureCompositor"),
                                            NSSelectorFromString(@"compositeSubpicture:ontoBuffer:place:displaySize:"));
    if (!method || ![NSClassFromString(@"VLCSampleBufferSubpicture") instancesRespondToSelector:NSSelectorFromString(@"regions")]
        || ![region instancesRespondToSelector:NSSelectorFromString(@"backingFrame")]
        || ![region instancesRespondToSelector:@selector(image)] || ![region instancesRespondToSelector:@selector(alpha)]) {
        NSLog(@"PiP subtitles: VLCKit has changed, not patched");
        return;
    }
    if (!getenv("NOPATCH")) method_setImplementation(method, (IMP)composite);
    [self check];
}

@end

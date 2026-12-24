#import <CoreImage/CoreImage.h>
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// In picture in picture, VLCKit draws the subtitles into each video frame with
// Core Image. It uses the GPU, which iOS denies to apps in the background, so
// the frames came out without subtitles as soon as the app was left. This
// gives VLCKit's compositor a CPU context, which works in the background too.
// Does nothing if a later VLCKit changes that class.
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
    __block int calls = 0, made = 0, saved = 0; __block double total = 0;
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
        if (calls % 20 == 0) {
            [log appendFormat:@"calls %d drawn %d avg %.1f ms format %.4s size %zux%zu\n", calls, made, made ? total / made : 0, (char *)&f, CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb)];
            [log writeToFile:[folder stringByAppendingString:@".txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }
        return r;
    }));
}

+ (void)load {
    [self check];
    if (getenv("NOPATCH")) return;
    Class compositor = NSClassFromString(@"VLCSubpictureCompositor");
    Method init = compositor ? class_getInstanceMethod(compositor, @selector(init)) : NULL;
    Ivar context = compositor ? class_getInstanceVariable(compositor, "_compositingContext") : NULL;
    if (!init || !context || method_getImplementation(init)
        == class_getMethodImplementation([NSObject class], @selector(init))) {
        NSLog(@"PiP subtitles: VLCKit has changed, not patched");
        return;
    }
    id (*original)(id, SEL) = (id (*)(id, SEL))method_getImplementation(init);
    IMP patched = imp_implementationWithBlock(^id(id self) {
        id made = original(self, @selector(init));
        if (made) {
            CIContext *cpu = [CIContext contextWithOptions:@{
                kCIContextWorkingColorSpace: [NSNull null],
                kCIContextUseSoftwareRenderer: @YES,
            }];
            object_setIvarWithStrongDefault(made, context, cpu);
        }
        return made;
    });
    method_setImplementation(init, patched);
}

@end

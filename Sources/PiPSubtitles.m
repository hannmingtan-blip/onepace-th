#import <CoreImage/CoreImage.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

// In picture in picture, VLCKit draws the subtitles into each video frame with
// Core Image. It uses the GPU, which iOS denies to apps in the background, so
// the frames came out without subtitles as soon as the app was left. This
// gives VLCKit's compositor a CPU context, which works in the background too.
// Does nothing if a later VLCKit changes that class.
@interface OPTHPiPSubtitles : NSObject
@end

@implementation OPTHPiPSubtitles

+ (void)load {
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

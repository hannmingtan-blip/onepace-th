#import "PiPDrawable.h"

@implementation PiPDrawable

- (void)addSubview:(UIView *)view {
    if (!self.container) return;
    view.frame = self.container.bounds;
    view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.container addSubview:view];
}

- (CGRect)bounds {
    return self.container ? self.container.bounds : CGRectZero;
}

- (id<VLCPictureInPictureMediaControlling>)mediaController {
    return self;
}

- (void (^)(id<VLCPictureInPictureWindowControlling>))pictureInPictureReady {
    __weak typeof(self) weakSelf = self;
    return ^(id<VLCPictureInPictureWindowControlling> controller) {
        weakSelf.pipController = controller;
        controller.stateChangeEventHandler = ^(BOOL active) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (weakSelf.pipStateChanged) weakSelf.pipStateChanged(active);
            });
        };
    };
}

- (void)play { [self.player play]; }
- (void)pause { [self.player pause]; }

- (void)seekBy:(int64_t)offset completion:(dispatch_block_t)completion {
    [self.player jumpWithOffset:(int)offset completion:completion];
}

- (int64_t)mediaLength {
    return self.player.media.length ? self.player.media.length.intValue : 0;
}

- (int64_t)mediaTime {
    return self.player.time.intValue;
}

- (BOOL)isMediaSeekable { return self.player.isSeekable; }
- (BOOL)isMediaPlaying { return self.player.isPlaying; }

@end

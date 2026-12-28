#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <VLCKit/VLCKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface PiPDrawable : NSObject <VLCDrawable, VLCPictureInPictureDrawable,
                                   VLCPictureInPictureMediaControlling>
@property (nonatomic, weak, nullable) UIView *container;
@property (nonatomic, weak, nullable) VLCMediaPlayer *player;
@property (nonatomic, strong, nullable) id<VLCPictureInPictureWindowControlling> pipController;
@property (nonatomic, copy, nullable) void (^pipStateChanged)(BOOL active);
@end

/// How drawing the subtitles into the small window went, for Settings.
NSString *PiPSubtitlesReport(void);

NS_ASSUME_NONNULL_END

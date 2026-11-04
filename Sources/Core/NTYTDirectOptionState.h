#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Separate from filtering Block Options and List Match Options.
typedef NS_ENUM(NSInteger, NTYTDirectOptionID) {
    NTYTDirectOptionIDHomeChipBar = 0,
    NTYTDirectOptionIDSearchChipBar = 1,
    NTYTDirectOptionIDWatchPageChipBar = 2,
    NTYTDirectOptionIDSubscriptionTabChipBar = 3,
    NTYTDirectOptionIDTopCornerRoundingBelowPlayer = 4,
    NTYTDirectOptionIDPullToFullscreenGesture = 5,
    NTYTDirectOptionIDPortraitFullscreen = 6,
};

@interface NTYTDirectOptionState : NSObject

@property(nonatomic, readonly) BOOL blockHomeChipBar;
@property(nonatomic, readonly) BOOL blockSearchChipBar;
@property(nonatomic, readonly) BOOL blockWatchPageChipBar;
@property(nonatomic, readonly) BOOL blockSubscriptionTabChipBar;
@property(nonatomic, readonly) BOOL blockTopCornerRoundingBelowPlayer;
@property(nonatomic, readonly) BOOL blockPullToFullscreenGesture;
@property(nonatomic, readonly) BOOL blockPortraitFullscreen;

- (instancetype)initWithBlockHomeChipBar:(BOOL)blockHomeChipBar
                     blockSearchChipBar:(BOOL)blockSearchChipBar
                  blockWatchPageChipBar:(BOOL)blockWatchPageChipBar
            blockSubscriptionTabChipBar:(BOOL)blockSubscriptionTabChipBar
      blockTopCornerRoundingBelowPlayer:(BOOL)blockTopCornerRoundingBelowPlayer
           blockPullToFullscreenGesture:(BOOL)blockPullToFullscreenGesture
                blockPortraitFullscreen:(BOOL)blockPortraitFullscreen NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
- (BOOL)valueForOption:(NTYTDirectOptionID)optionID;
+ (instancetype)allOffState;

@end

NS_ASSUME_NONNULL_END

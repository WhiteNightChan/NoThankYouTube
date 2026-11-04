#import "NTYTDirectOptionState.h"

@implementation NTYTDirectOptionState

- (instancetype)initWithBlockHomeChipBar:(BOOL)blockHomeChipBar
                     blockSearchChipBar:(BOOL)blockSearchChipBar
                  blockWatchPageChipBar:(BOOL)blockWatchPageChipBar
            blockSubscriptionTabChipBar:(BOOL)blockSubscriptionTabChipBar
      blockTopCornerRoundingBelowPlayer:(BOOL)blockTopCornerRoundingBelowPlayer
           blockPullToFullscreenGesture:(BOOL)blockPullToFullscreenGesture
                blockPortraitFullscreen:(BOOL)blockPortraitFullscreen {
    self = [super init];
    if (self) {
        _blockHomeChipBar = blockHomeChipBar;
        _blockSearchChipBar = blockSearchChipBar;
        _blockWatchPageChipBar = blockWatchPageChipBar;
        _blockSubscriptionTabChipBar = blockSubscriptionTabChipBar;
        _blockTopCornerRoundingBelowPlayer = blockTopCornerRoundingBelowPlayer;
        _blockPullToFullscreenGesture = blockPullToFullscreenGesture;
        _blockPortraitFullscreen = blockPortraitFullscreen;
    }
    return self;
}

- (BOOL)valueForOption:(NTYTDirectOptionID)optionID {
    switch (optionID) {
        case NTYTDirectOptionIDHomeChipBar: return self.blockHomeChipBar;
        case NTYTDirectOptionIDSearchChipBar: return self.blockSearchChipBar;
        case NTYTDirectOptionIDWatchPageChipBar: return self.blockWatchPageChipBar;
        case NTYTDirectOptionIDSubscriptionTabChipBar: return self.blockSubscriptionTabChipBar;
        case NTYTDirectOptionIDTopCornerRoundingBelowPlayer: return self.blockTopCornerRoundingBelowPlayer;
        case NTYTDirectOptionIDPullToFullscreenGesture: return self.blockPullToFullscreenGesture;
        case NTYTDirectOptionIDPortraitFullscreen: return self.blockPortraitFullscreen;
    }
    return NO;
}

+ (instancetype)allOffState {
    static NTYTDirectOptionState *directOptionState;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        directOptionState = [[self alloc] initWithBlockHomeChipBar:NO
                                              blockSearchChipBar:NO
                                           blockWatchPageChipBar:NO
                                     blockSubscriptionTabChipBar:NO
                               blockTopCornerRoundingBelowPlayer:NO
                                    blockPullToFullscreenGesture:NO
                                         blockPortraitFullscreen:NO];
    });
    return directOptionState;
}

@end

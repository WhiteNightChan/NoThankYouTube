#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

#import <YouTubeHeader/YTChipCloudCollectionViewController.h>
#import <YouTubeHeader/YTFeedFilterChipBarControllerImpl.h>
#import <YouTubeHeader/YTIRenderer.h>
#import <YouTubeHeader/YTMySubsFilterHeaderViewController.h>
#import <YouTubeHeader/YTRelatedChipItemSectionControllerFactory.h>
#import <YouTubeHeader/YTWatchNextView.h>
#import <YouTubeHeader/YTWatchPullToFullController.h>
#import <YouTubeHeader/YTWatchViewController.h>

#import "Core/NTYTRuntimeModel.h"
#import "Core/NTYTSnapshotHolder.h"
#import "NTYTContentQualifier.h"

%group NTYTDirectHomeChipBar
%hook YTFeedFilterChipBarControllerImpl
- (void)updateWithCollectionViewController:(id)controller
                    feedFilterChipBarHost:(id)host
                feedFilterChipBarRenderer:(id)renderer
                         browseIdentifier:(id)browseIdentifier
                              sectionList:(id)sectionList {
    BOOL suppress = NO;
    @try {
        NTYTRuntimeSettingsSnapshot *snapshot = [[NTYTSnapshotHolder sharedHolder] currentSnapshot];
        suppress = snapshot.directOptionState.blockHomeChipBar;
    } @catch (__unused NSException *exception) {
    }
    if (suppress) return;
    %orig(controller, host, renderer, browseIdentifier, sectionList);
}
%end
%end

%group NTYTDirectSearchChipBar
%hook YTChipCloudCollectionViewController
- (void)enableFilterChips {
    BOOL suppress = NO;
    @try {
        NTYTRuntimeSettingsSnapshot *snapshot = [[NTYTSnapshotHolder sharedHolder] currentSnapshot];
        suppress = snapshot.directOptionState.blockSearchChipBar;
    } @catch (__unused NSException *exception) {
    }
    if (suppress) return;
    %orig;
}
%end
%end

%group NTYTDirectWatchPageChipBar
%hook YTRelatedChipItemSectionControllerFactory
- (id)customHeaderForRenderer:(id)renderer
               feedController:(id)feedController
            sectionController:(id)sectionController {
    BOOL suppress = NO;
    @try {
        NTYTRuntimeSettingsSnapshot *snapshot = [[NTYTSnapshotHolder sharedHolder] currentSnapshot];
        suppress = snapshot.directOptionState.blockWatchPageChipBar;
    } @catch (__unused NSException *exception) {
    }
    if (suppress) return nil;
    return %orig(renderer, feedController, sectionController);
}
%end
%end

%group NTYTDirectSubscriptionTabChipBar
%hook YTMySubsFilterHeaderViewController
- (void)loadElementRenderer:(YTIRenderer *)renderer {
    BOOL suppress = NO;
    @try {
        NTYTRuntimeSettingsSnapshot *snapshot = [[NTYTSnapshotHolder sharedHolder] currentSnapshot];
        if (snapshot.directOptionState.blockSubscriptionTabChipBar) {
            NTYTSubscriptionChipBarQualification qualification =
                [NTYTContentQualifier subscriptionChipBarQualificationForRenderer:renderer];
            suppress = qualification == NTYTSubscriptionChipBarQualificationConfirmed;
        }
    } @catch (__unused NSException *exception) {
    }
    if (suppress) return;
    %orig(renderer);
}
%end
%end

%group NTYTDirectTopCornerRounding
%hook YTWatchNextView
- (void)showRoundedCorners:(BOOL)show {
    BOOL suppress = NO;
    @try {
        NTYTRuntimeSettingsSnapshot *snapshot = [[NTYTSnapshotHolder sharedHolder] currentSnapshot];
        suppress = snapshot.directOptionState.blockTopCornerRoundingBelowPlayer;
    } @catch (__unused NSException *exception) {
    }
    %orig(suppress ? NO : show);
}
%end
%end

%group NTYTDirectPullToFullscreen
%hook YTWatchPullToFullController
- (BOOL)shouldRecognizeOverscrollEventsFromWatchOverscrollController:(id)controller {
    BOOL suppress = NO;
    @try {
        NTYTRuntimeSettingsSnapshot *snapshot = [[NTYTSnapshotHolder sharedHolder] currentSnapshot];
        suppress = snapshot.directOptionState.blockPullToFullscreenGesture;
    } @catch (__unused NSException *exception) {
    }
    if (suppress) return NO;
    return %orig(controller);
}
%end
%end

%group NTYTDirectPortraitFullscreen
%hook YTWatchViewController
- (UIInterfaceOrientationMask)preferredFullscreenOrientations {
    NTYTRuntimeSettingsSnapshot *snapshot = nil;
    @try {
        snapshot = [[NTYTSnapshotHolder sharedHolder] currentSnapshot];
    } @catch (__unused NSException *exception) {
    }
    // Capture this invocation's Snapshot, then always obtain native policy before transforming it.
    UIInterfaceOrientationMask nativeMask = %orig;
    @try {
        if (snapshot.directOptionState.blockPortraitFullscreen) {
            UIInterfaceOrientationMask filteredMask = nativeMask &
                ~(UIInterfaceOrientationMaskPortrait | UIInterfaceOrientationMaskPortraitUpsideDown);
            return (filteredMask & UIInterfaceOrientationMaskLandscape) != 0
                ? filteredMask : UIInterfaceOrientationMaskLandscape;
        }
    } @catch (__unused NSException *exception) {
    }
    return nativeMask;
}
%end
%end

static BOOL NTYTDirectBindingAvailable(NSString *className, SEL selector) {
    Class targetClass = NSClassFromString(className);
    return targetClass && class_getInstanceMethod(targetClass, selector) != NULL;
}

%ctor {
    @autoreleasepool {
        // Installation depends on physical capability, never on initial Option state.
        if (NTYTDirectBindingAvailable(@"YTFeedFilterChipBarControllerImpl",
            NSSelectorFromString(@"updateWithCollectionViewController:feedFilterChipBarHost:feedFilterChipBarRenderer:browseIdentifier:sectionList:"))) {
            %init(NTYTDirectHomeChipBar);
        }
        if (NTYTDirectBindingAvailable(@"YTChipCloudCollectionViewController", NSSelectorFromString(@"enableFilterChips"))) {
            %init(NTYTDirectSearchChipBar);
        }
        if (NTYTDirectBindingAvailable(@"YTRelatedChipItemSectionControllerFactory",
            NSSelectorFromString(@"customHeaderForRenderer:feedController:sectionController:"))) {
            %init(NTYTDirectWatchPageChipBar);
        }
        if (NTYTDirectBindingAvailable(@"YTMySubsFilterHeaderViewController", NSSelectorFromString(@"loadElementRenderer:"))) {
            %init(NTYTDirectSubscriptionTabChipBar);
        }
        if (NTYTDirectBindingAvailable(@"YTWatchNextView", NSSelectorFromString(@"showRoundedCorners:"))) {
            %init(NTYTDirectTopCornerRounding);
        }
        if (NTYTDirectBindingAvailable(@"YTWatchPullToFullController",
            NSSelectorFromString(@"shouldRecognizeOverscrollEventsFromWatchOverscrollController:"))) {
            %init(NTYTDirectPullToFullscreen);
        }
        if (NTYTDirectBindingAvailable(@"YTWatchViewController", NSSelectorFromString(@"preferredFullscreenOrientations"))) {
            %init(NTYTDirectPortraitFullscreen);
        }
    }
}

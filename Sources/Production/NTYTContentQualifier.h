#import <Foundation/Foundation.h>

#import "Core/NTYTSemanticQualification.h"

@class YTIElementRenderer;
@class YTIRenderer;

NS_ASSUME_NONNULL_BEGIN

// CQMDE-owned local result for the Subscription header flow only.
typedef NS_ENUM(NSInteger, NTYTSubscriptionChipBarQualification) {
    NTYTSubscriptionChipBarQualificationNotConfirmed = 0,
    NTYTSubscriptionChipBarQualificationConfirmed = 1,
    NTYTSubscriptionChipBarQualificationUnavailable = 2,
};

// Production passes this opaque CQMDE context to extraction after Option evaluation.
@interface NTYTElementQualification : NSObject
@property(nonatomic, strong, readonly) NTYTSemanticQualificationResult *semanticResult;
- (instancetype)init NS_UNAVAILABLE;
@end

@interface NTYTContentQualifier : NSObject

+ (NTYTSubscriptionChipBarQualification)subscriptionChipBarQualificationForRenderer:(nullable YTIRenderer *)renderer;

+ (NTYTElementQualification *)qualificationForElementRenderer:(YTIElementRenderer *)elementRenderer;
// The continuation route supports only the standalone Horizontal Shelf target.
+ (NTYTElementQualification *)qualificationForStandaloneHorizontalElementRenderer:(YTIElementRenderer *)elementRenderer;
// Receives an already resolved HorizontalList unit; never filters individual cells.
+ (NTYTSemanticQualificationResult *)qualificationForHorizontalListItems:(NSArray *)items;

@end

NS_ASSUME_NONNULL_END

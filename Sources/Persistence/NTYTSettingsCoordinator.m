#import "NTYTSettingsCoordinator.h"

#import "Core/NTYTListDefinition.h"
#import "Core/NTYTRuntimeModel.h"
#import "Core/NTYTSnapshotHolder.h"
#import "DSL/NTYTDSLParser.h"
#import "Debug/LogHelper.h"
#import "NTYTSettingsStore.h"
#import "NTYTSettingsTransferModels.h"
#import "NTYTSnapshotAssembler.h"
#import "NTYTStoredSettings.h"

static void *NTYTSettingsQueueKey = &NTYTSettingsQueueKey;

static BOOL NTYTIsValidBlockOptionID(NTYTBlockOptionID optionID) {
    switch (optionID) {
        case NTYTBlockOptionIDShorts:
        case NTYTBlockOptionIDPost:
        case NTYTBlockOptionIDPlaylist:
        case NTYTBlockOptionIDMix:
        case NTYTBlockOptionIDHorizontalShelf:
        case NTYTBlockOptionIDFromYouTube:
        case NTYTBlockOptionIDAdSupportedFreeMovie:
        case NTYTBlockOptionIDCellDivider:
        case NTYTBlockOptionIDStation:
            return YES;
    }
    return NO;
}

static BOOL NTYTIsValidDirectOptionID(NTYTDirectOptionID optionID) {
    switch (optionID) {
        case NTYTDirectOptionIDHomeChipBar:
        case NTYTDirectOptionIDSearchChipBar:
        case NTYTDirectOptionIDWatchPageChipBar:
        case NTYTDirectOptionIDSubscriptionTabChipBar:
        case NTYTDirectOptionIDTopCornerRoundingBelowPlayer:
        case NTYTDirectOptionIDPullToFullscreenGesture:
        case NTYTDirectOptionIDPortraitFullscreen:
            return YES;
    }
    return NO;
}

@interface NTYTMutationResult ()

- (instancetype)initWithSuccess:(BOOL)success
                        noChange:(BOOL)noChange
                       errorCode:(NTYTMutationErrorCode)errorCode
                   failureReason:(NTYTMutationFailureReason)failureReason
                 underlyingError:(nullable NSError *)underlyingError;

@end

@interface NTYTImportCommitResult ()
- (instancetype)initWithStatus:(NTYTImportCommitStatus)status
                         token:(nullable NSUUID *)token
                     lifecycle:(NTYTSettingsLifecycleState)lifecycle
                         error:(nullable NSError *)error;
@end

@implementation NTYTImportCommitResult

- (instancetype)initWithStatus:(NTYTImportCommitStatus)status
                         token:(NSUUID *)token
                     lifecycle:(NTYTSettingsLifecycleState)lifecycle
                         error:(NSError *)error {
    self = [super init];
    if (self) {
        _status = status;
        _confirmationToken = token;
        _destinationLifecycle = lifecycle;
        _error = error;
    }
    return self;
}

@end

@implementation NTYTMutationResult

- (instancetype)initWithSuccess:(BOOL)success
                        noChange:(BOOL)noChange
                       errorCode:(NTYTMutationErrorCode)errorCode
                   failureReason:(NTYTMutationFailureReason)failureReason
                 underlyingError:(NSError *)underlyingError {
    self = [super init];
    if (self) {
        _success = success;
        _noChange = noChange;
        _errorCode = errorCode;
        _failureReason = failureReason;
        _underlyingError = underlyingError;
    }
    return self;
}

+ (instancetype)successResult {
    return [[self alloc] initWithSuccess:YES
                               noChange:NO
                              errorCode:NTYTMutationErrorNone
                          failureReason:NTYTMutationFailureReasonNone
                        underlyingError:nil];
}

+ (instancetype)noChangeResult {
    return [[self alloc] initWithSuccess:YES
                               noChange:YES
                              errorCode:NTYTMutationErrorNone
                          failureReason:NTYTMutationFailureReasonNone
                        underlyingError:nil];
}

+ (instancetype)failureWithCode:(NTYTMutationErrorCode)code
                         reason:(NTYTMutationFailureReason)reason
                underlyingError:(NSError *)underlyingError {
    return [[self alloc] initWithSuccess:NO
                               noChange:NO
                              errorCode:code
                          failureReason:reason
                        underlyingError:underlyingError];
}

@end

@interface NTYTSettingsCoordinator ()

@property(nonatomic, strong) NTYTSettingsStore *store;
@property(nonatomic) dispatch_queue_t settingsQueue;
@property(nonatomic) NTYTSettingsLifecycleState internalLifecycleState;
@property(nonatomic, strong) NTYTStoredSettings *committedSettings;
@property(nonatomic, strong) NSUUID *destinationStateToken;

- (instancetype)initPrivate;
- (void)loadInitialStateOnQueue;
- (void)performSynchronous:(dispatch_block_t)block;
- (BOOL)mutationsAllowedOnQueue;
- (NTYTMutationResult *)commitCandidateSettingsOnQueue:(NTYTStoredSettings *)candidate;
- (BOOL)commitPreparedSettingsOnQueue:(NTYTStoredSettings *)settings
                              snapshot:(NTYTRuntimeSettingsSnapshot *)snapshot
                                 error:(NSError * _Nullable * _Nullable)error;
- (BOOL)settings:(NTYTStoredSettings *)first
  semanticallyEqualTo:(NTYTStoredSettings *)second;
- (NTYTStoredSettings *)settingsByReplacingList:(NTYTStoredList *)list
                                          listID:(NTYTListID)listID;
- (NTYTStoredSettings *)settingsByReplacingBlockOption:(NTYTBlockOptionID)optionID
                                               value:(BOOL)value;
- (NTYTStoredSettings *)settingsByReplacingDirectOption:(NTYTDirectOptionID)optionID
                                                value:(BOOL)value;
- (NSUInteger)findRuleID:(NSUUID *)ruleID inRuleSequence:(NSArray<NTYTStoredRule *> *)ruleSequence;
- (BOOL)ruleSequence:(NSArray<NTYTStoredRule *> *)ruleSequence
    containExpressionDuplicate:(NSString *)expression
               excludingRuleID:(nullable NSUUID *)excludedRuleID;
- (nullable NTYTMutationResult *)validateExpression:(NSString *)expression
                                          identifier:(NSUUID *)identifier;

@end

@implementation NTYTSettingsCoordinator

+ (instancetype)sharedCoordinator {
    static NTYTSettingsCoordinator *coordinator;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        coordinator = [[self alloc] initPrivate];
    });
    return coordinator;
}

- (instancetype)initPrivate {
    self = [super init];
    if (self) {
        _store = [[NTYTSettingsStore alloc] init];
        _settingsQueue = dispatch_queue_create("com.whitenightchan.nothankyoutube.settings", DISPATCH_QUEUE_SERIAL);
        dispatch_queue_set_specific(_settingsQueue,
                                    NTYTSettingsQueueKey,
                                    NTYTSettingsQueueKey,
                                    NULL);
        _committedSettings = [NTYTStoredSettings emptySettings];
        _internalLifecycleState = NTYTSettingsLifecycleStateUnusable;
        _destinationStateToken = [NSUUID UUID];
        [self performSynchronous:^{
            [self loadInitialStateOnQueue];
        }];
    }
    return self;
}

- (instancetype)init {
    return [NTYTSettingsCoordinator sharedCoordinator];
}

- (void)performSynchronous:(dispatch_block_t)block {
    if (dispatch_get_specific(NTYTSettingsQueueKey)) {
        block();
    } else {
        dispatch_sync(self.settingsQueue, block);
    }
}

- (void)loadInitialStateOnQueue {
    NTYTSettingsLoadResult *loadResult = [self.store load];

    NTYTLog(@"[Settings] initial load state=%@",
            NTYTSettingsLifecycleDescription(loadResult.lifecycleState));

    if (loadResult.lifecycleState == NTYTSettingsLifecycleStateUnusable ||
        !loadResult.rawSettings) {
        self.committedSettings = [NTYTStoredSettings emptySettings];
        self.internalLifecycleState = NTYTSettingsLifecycleStateUnusable;
        [[NTYTSnapshotHolder sharedHolder]
            publishSnapshot:[NTYTRuntimeSettingsSnapshot emptySnapshot]];

        NTYTLog(@"[Settings] startup fail-open: unusable settings");

        return;
    }

    NSError *assemblyError = nil;
    NTYTSnapshotAssemblyResult *assembly =
        [NTYTSnapshotAssembler assembleRawSettings:loadResult.rawSettings
                                             error:&assemblyError];
    if (!assembly) {
        self.committedSettings = [NTYTStoredSettings emptySettings];
        self.internalLifecycleState = NTYTSettingsLifecycleStateUnusable;
        [[NTYTSnapshotHolder sharedHolder]
            publishSnapshot:[NTYTRuntimeSettingsSnapshot emptySnapshot]];

        NTYTLog(@"[Settings] snapshot assembly failed: %@",
                assemblyError.localizedDescription ?: @"<unknown>");

        return;
    }

    self.committedSettings = assembly.acceptedSettings;
    if (loadResult.lifecycleState == NTYTSettingsLifecycleStateAbsent) {
        self.internalLifecycleState = NTYTSettingsLifecycleStateAbsent;
    } else if (loadResult.lifecycleState == NTYTSettingsLifecycleStateSupportedDegraded ||
               assembly.hadDegradation) {
        self.internalLifecycleState = NTYTSettingsLifecycleStateSupportedDegraded;
    } else {
        self.internalLifecycleState = NTYTSettingsLifecycleStateSupportedValid;
    }

    [[NTYTSnapshotHolder sharedHolder] publishSnapshot:assembly.snapshot];

    NTYTLog(@"[Settings] initial snapshot published state=%@ degraded=%@",
            NTYTSettingsLifecycleDescription(self.internalLifecycleState),
            assembly.hadDegradation ? @"YES" : @"NO");
}

- (NTYTSettingsLifecycleState)lifecycleState {
    __block NTYTSettingsLifecycleState state;
    [self performSynchronous:^{
        state = self.internalLifecycleState;
    }];
    return state;
}

- (BOOL)mutationsAllowedOnQueue {
    return self.internalLifecycleState == NTYTSettingsLifecycleStateAbsent ||
           self.internalLifecycleState == NTYTSettingsLifecycleStateSupportedValid;
}

- (BOOL)mutationsAllowed {
    __block BOOL allowed = NO;
    [self performSynchronous:^{
        allowed = [self mutationsAllowedOnQueue];
    }];
    return allowed;
}

- (NSArray<NTYTStoredRule *> *)ruleSequenceForListID:(NTYTListID)listID {
    __block NSArray<NTYTStoredRule *> *ruleSequence;
    [self performSynchronous:^{
        ruleSequence = [[self.committedSettings listForID:listID].ruleSequence copy];
    }];
    return ruleSequence ?: @[];
}

- (BOOL)effectiveValueForOption:(NTYTListOptionID)optionID listID:(NTYTListID)listID {
    __block BOOL value = NO;
    [self performSynchronous:^{
        NTYTListDefinition *definition = [NTYTListDefinition definitionForListID:listID];
        if (!definition || ![definition supportsOption:optionID]) {
            value = NO;
            return;
        }
        NSNumber *override = [self.committedSettings listForID:listID]
            .optionOverrides[@(optionID)];
        value = override ? override.boolValue : [definition defaultValueForOption:optionID];
    }];
    return value;
}

- (BOOL)effectiveValueForBlockOption:(NTYTBlockOptionID)optionID {
    __block BOOL value = NO;
    [self performSynchronous:^{
        if (!NTYTIsValidBlockOptionID(optionID)) return;
        value = [self.committedSettings.blockOptionState valueForOption:optionID];
    }];
    return value;
}

- (BOOL)effectiveValueForDirectOption:(NTYTDirectOptionID)optionID {
    __block BOOL value = NO;
    [self performSynchronous:^{
        if (!NTYTIsValidDirectOptionID(optionID)) return;
        value = [self.committedSettings.directOptionState valueForOption:optionID];
    }];
    return value;
}

- (NTYTMutationResult *)addExpression:(NSString *)rawExpression listID:(NTYTListID)listID {
    __block NTYTMutationResult *result;
    [self performSynchronous:^{
        if (![self mutationsAllowedOnQueue]) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorMutationProtected
                                                 reason:NTYTMutationFailureReasonMutationProtected
                                           underlyingError:nil];
            return;
        }
        NTYTListDefinition *definition = [NTYTListDefinition definitionForListID:listID];
        if (!definition) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorInvalidRequest
                                                 reason:NTYTMutationFailureReasonInvalidList
                                           underlyingError:nil];
            return;
        }

        NSUUID *validationIdentifier =
            [[NSUUID alloc] initWithUUIDString:@"00000000-0000-0000-0000-000000000000"];
        NTYTMutationResult *validation =
            [self validateExpression:rawExpression identifier:validationIdentifier];
        if (validation) {
            result = validation;
            return;
        }

        NTYTStoredList *currentList = [self.committedSettings listForID:listID];
        if ([self ruleSequence:currentList.ruleSequence
            containExpressionDuplicate:rawExpression
                       excludingRuleID:nil]) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorDuplicateExpression
                                                 reason:NTYTMutationFailureReasonDuplicateExpression
                                           underlyingError:nil];
            return;
        }

        NSMutableSet<NSUUID *> *existingIDs = [NSMutableSet set];
        for (NTYTListDefinition *otherDefinition in NTYTListDefinition.allDefinitions) {
            for (NTYTStoredRule *rule in [self.committedSettings listForID:otherDefinition.listID].ruleSequence) {
                [existingIDs addObject:rule.identifier];
            }
        }
        NSUUID *identifier = nil;
        do {
            identifier = [NSUUID UUID];
        } while ([existingIDs containsObject:identifier]);

        NSMutableArray *ruleSequence = [currentList.ruleSequence mutableCopy];
        [ruleSequence addObject:[[NTYTStoredRule alloc] initWithIdentifier:identifier
                                                        expression:rawExpression]];
        NTYTStoredList *candidateList =
            [[NTYTStoredList alloc] initWithOptionOverrides:currentList.optionOverrides
                                                      ruleSequence:ruleSequence];
        result = [self commitCandidateSettingsOnQueue:
            [self settingsByReplacingList:candidateList listID:listID]];
    }];
    return result;
}

- (NTYTMutationResult *)editRuleID:(NSUUID *)ruleID
                        expression:(NSString *)rawExpression
                            listID:(NTYTListID)listID {
    __block NTYTMutationResult *result;
    [self performSynchronous:^{
        if (![self mutationsAllowedOnQueue]) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorMutationProtected
                                                 reason:NTYTMutationFailureReasonMutationProtected
                                           underlyingError:nil];
            return;
        }
        NTYTStoredList *currentList = [self.committedSettings listForID:listID];
        NSUInteger index = [self findRuleID:ruleID inRuleSequence:currentList.ruleSequence];
        if (index == NSNotFound) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorRuleNotFound
                                                 reason:NTYTMutationFailureReasonRuleNotFound
                                           underlyingError:nil];
            return;
        }
        NTYTStoredRule *currentRule = currentList.ruleSequence[index];
        if ([currentRule.expression isEqualToString:rawExpression]) {
            result = [NTYTMutationResult noChangeResult];
            return;
        }

        NTYTMutationResult *validation =
            [self validateExpression:rawExpression identifier:ruleID];
        if (validation) {
            result = validation;
            return;
        }
        if ([self ruleSequence:currentList.ruleSequence
            containExpressionDuplicate:rawExpression
                       excludingRuleID:ruleID]) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorDuplicateExpression
                                                 reason:NTYTMutationFailureReasonDuplicateExpression
                                           underlyingError:nil];
            return;
        }

        NSMutableArray *ruleSequence = [currentList.ruleSequence mutableCopy];
        ruleSequence[index] = [[NTYTStoredRule alloc] initWithIdentifier:ruleID
                                                       expression:rawExpression];
        NTYTStoredList *candidateList =
            [[NTYTStoredList alloc] initWithOptionOverrides:currentList.optionOverrides
                                                      ruleSequence:ruleSequence];
        result = [self commitCandidateSettingsOnQueue:
            [self settingsByReplacingList:candidateList listID:listID]];
    }];
    return result;
}

- (NTYTMutationResult *)deleteRuleID:(NSUUID *)ruleID listID:(NTYTListID)listID {
    return [self deleteRuleIDs:ruleID ? @[ruleID] : @[] listID:listID];
}

- (NTYTMutationResult *)deleteRuleIDs:(NSArray<NSUUID *> *)ruleIDs listID:(NTYTListID)listID {
    __block NTYTMutationResult *result;
    [self performSynchronous:^{
        if (![self mutationsAllowedOnQueue]) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorMutationProtected
                                                 reason:NTYTMutationFailureReasonMutationProtected
                                           underlyingError:nil];
            return;
        }
        if (ruleIDs.count == 0) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorInvalidRequest
                                                 reason:NTYTMutationFailureReasonNoRuleSelected
                                           underlyingError:nil];
            return;
        }

        NTYTStoredList *currentList = [self.committedSettings listForID:listID];
        NSSet<NSUUID *> *targetIDs = [NSSet setWithArray:ruleIDs];
        if (targetIDs.count != ruleIDs.count) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorInvalidRequest
                                                 reason:NTYTMutationFailureReasonDuplicateRuleIdentifiers
                                           underlyingError:nil];
            return;
        }
        for (NSUUID *targetID in targetIDs) {
            if ([self findRuleID:targetID inRuleSequence:currentList.ruleSequence] == NSNotFound) {
                result = [NTYTMutationResult failureWithCode:NTYTMutationErrorRuleNotFound
                                                     reason:NTYTMutationFailureReasonSelectedRuleMissing
                                           underlyingError:nil];
                return;
            }
        }

        NSMutableArray<NTYTStoredRule *> *ruleSequence = [NSMutableArray array];
        for (NTYTStoredRule *rule in currentList.ruleSequence) {
            if (![targetIDs containsObject:rule.identifier]) {
                [ruleSequence addObject:rule];
            }
        }
        NTYTStoredList *candidateList =
            [[NTYTStoredList alloc] initWithOptionOverrides:currentList.optionOverrides
                                                      ruleSequence:ruleSequence];
        result = [self commitCandidateSettingsOnQueue:
            [self settingsByReplacingList:candidateList listID:listID]];
    }];
    return result;
}

- (NTYTMutationResult *)moveRuleID:(NSUUID *)ruleID
                           toIndex:(NSUInteger)destinationIndex
                            listID:(NTYTListID)listID {
    __block NTYTMutationResult *result;
    [self performSynchronous:^{
        if (![self mutationsAllowedOnQueue]) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorMutationProtected
                                                 reason:NTYTMutationFailureReasonMutationProtected
                                           underlyingError:nil];
            return;
        }
        NTYTStoredList *currentList = [self.committedSettings listForID:listID];
        NSUInteger sourceIndex = [self findRuleID:ruleID inRuleSequence:currentList.ruleSequence];
        if (sourceIndex == NSNotFound) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorRuleNotFound
                                                 reason:NTYTMutationFailureReasonRuleNotFound
                                           underlyingError:nil];
            return;
        }
        if (destinationIndex >= currentList.ruleSequence.count) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorInvalidRequest
                                                 reason:NTYTMutationFailureReasonInvalidDestinationPosition
                                           underlyingError:nil];
            return;
        }
        if (sourceIndex == destinationIndex) {
            result = [NTYTMutationResult noChangeResult];
            return;
        }

        NSMutableArray<NTYTStoredRule *> *ruleSequence = [currentList.ruleSequence mutableCopy];
        NTYTStoredRule *rule = ruleSequence[sourceIndex];
        [ruleSequence removeObjectAtIndex:sourceIndex];
        [ruleSequence insertObject:rule atIndex:destinationIndex];
        NTYTStoredList *candidateList =
            [[NTYTStoredList alloc] initWithOptionOverrides:currentList.optionOverrides
                                                      ruleSequence:ruleSequence];
        result = [self commitCandidateSettingsOnQueue:
            [self settingsByReplacingList:candidateList listID:listID]];
    }];
    return result;
}

- (NTYTMutationResult *)setEffectiveValue:(BOOL)value
                                forOption:(NTYTListOptionID)optionID
                                    listID:(NTYTListID)listID {
    __block NTYTMutationResult *result;
    [self performSynchronous:^{
        if (![self mutationsAllowedOnQueue]) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorMutationProtected
                                                 reason:NTYTMutationFailureReasonMutationProtected
                                           underlyingError:nil];
            return;
        }
        NTYTListDefinition *definition = [NTYTListDefinition definitionForListID:listID];
        if (!definition || ![definition supportsOption:optionID]) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorInvalidRequest
                                                 reason:NTYTMutationFailureReasonUnsupportedOption
                                           underlyingError:nil];
            return;
        }
        NTYTStoredList *currentList = [self.committedSettings listForID:listID];
        NSNumber *currentOverride = currentList.optionOverrides[@(optionID)];
        BOOL currentValue = currentOverride
            ? currentOverride.boolValue
            : [definition defaultValueForOption:optionID];
        if (currentValue == value) {
            result = [NTYTMutationResult noChangeResult];
            return;
        }

        NSMutableDictionary<NSNumber *, NSNumber *> *overrides =
            [currentList.optionOverrides mutableCopy];
        BOOL defaultValue = [definition defaultValueForOption:optionID];
        if (value == defaultValue) {
            [overrides removeObjectForKey:@(optionID)];
        } else {
            overrides[@(optionID)] = @(value);
        }
        NTYTStoredList *candidateList =
            [[NTYTStoredList alloc] initWithOptionOverrides:overrides
                                                      ruleSequence:currentList.ruleSequence];
        result = [self commitCandidateSettingsOnQueue:
            [self settingsByReplacingList:candidateList listID:listID]];
    }];
    return result;
}

- (NTYTMutationResult *)setEffectiveValue:(BOOL)value
                           forBlockOption:(NTYTBlockOptionID)optionID {
    __block NTYTMutationResult *result;
    [self performSynchronous:^{
        if (![self mutationsAllowedOnQueue]) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorMutationProtected
                                                 reason:NTYTMutationFailureReasonMutationProtected
                                        underlyingError:nil];
            return;
        }
        if (!NTYTIsValidBlockOptionID(optionID)) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorInvalidRequest
                                                 reason:NTYTMutationFailureReasonUnsupportedOption
                                        underlyingError:nil];
            return;
        }
        if ([self.committedSettings.blockOptionState valueForOption:optionID] == value) {
            result = [NTYTMutationResult noChangeResult];
            return;
        }
        result = [self commitCandidateSettingsOnQueue:
            [self settingsByReplacingBlockOption:optionID value:value]];
    }];
    return result;
}

- (NTYTMutationResult *)setEffectiveValue:(BOOL)value
                          forDirectOption:(NTYTDirectOptionID)optionID {
    __block NTYTMutationResult *result;
    [self performSynchronous:^{
        if (![self mutationsAllowedOnQueue]) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorMutationProtected
                                                 reason:NTYTMutationFailureReasonMutationProtected
                                        underlyingError:nil];
            return;
        }
        if (!NTYTIsValidDirectOptionID(optionID)) {
            result = [NTYTMutationResult failureWithCode:NTYTMutationErrorInvalidRequest
                                                 reason:NTYTMutationFailureReasonUnsupportedOption
                                        underlyingError:nil];
            return;
        }
        if ([self.committedSettings.directOptionState valueForOption:optionID] == value) {
            result = [NTYTMutationResult noChangeResult];
            return;
        }
        result = [self commitCandidateSettingsOnQueue:
            [self settingsByReplacingDirectOption:optionID value:value]];
    }];
    return result;
}

- (NTYTMutationResult *)commitCandidateSettingsOnQueue:(NTYTStoredSettings *)candidate {
    NSError *snapshotError = nil;
    NTYTRuntimeSettingsSnapshot *candidateSnapshot =
        [NTYTSnapshotAssembler buildStrictSnapshotForSettings:candidate
                                                        error:&snapshotError];
    if (!candidateSnapshot) {
        NTYTLog(@"[Settings] candidate snapshot build failed: %@",
                snapshotError.localizedDescription ?: @"<unknown>");

        return [NTYTMutationResult failureWithCode:NTYTMutationErrorSnapshotBuild
                                           reason:NTYTMutationFailureReasonSnapshotBuildFailed
                                  underlyingError:snapshotError];
    }

    NSError *commitError = nil;
    if (![self commitPreparedSettingsOnQueue:candidate snapshot:candidateSnapshot error:&commitError]) {
        NTYTLog(@"[Settings] disk commit failed: %@",
                commitError.localizedDescription ?: @"<unknown>");

        return [NTYTMutationResult failureWithCode:NTYTMutationErrorPersistence
                                           reason:NTYTMutationFailureReasonPersistenceFailed
                                  underlyingError:commitError];
    }

    NTYTLog(@"[Settings] mutation committed and snapshot published");

    return [NTYTMutationResult successResult];
}

- (NTYTStoredSettings *)settingsByReplacingList:(NTYTStoredList *)list
                                          listID:(NTYTListID)listID {
    NSMutableDictionary<NSNumber *, NTYTStoredList *> *listStateMap =
        [self.committedSettings.listStateMap mutableCopy];
    listStateMap[@(listID)] = list;
    return [[NTYTStoredSettings alloc] initWithListStateMap:listStateMap
                                            blockOptionState:self.committedSettings.blockOptionState
                                           directOptionState:self.committedSettings.directOptionState];
}

- (BOOL)commitPreparedSettingsOnQueue:(NTYTStoredSettings *)settings
                              snapshot:(NTYTRuntimeSettingsSnapshot *)snapshot
                                 error:(NSError **)error {
    // Called under settingsQueue; disk failure leaves all authoritative in-memory state intact.
    if (![self.store commitSettings:settings error:error]) {
        return NO;
    }
    self.committedSettings = settings;
    self.internalLifecycleState = NTYTSettingsLifecycleStateSupportedValid;
    self.destinationStateToken = [NSUUID UUID];
    [[NTYTSnapshotHolder sharedHolder] publishSnapshot:snapshot];
    return YES;
}

- (BOOL)settings:(NTYTStoredSettings *)first
  semanticallyEqualTo:(NTYTStoredSettings *)second {
    NTYTBlockOptionState *firstBlockOptionState = first.blockOptionState;
    NTYTBlockOptionState *secondBlockOptionState = second.blockOptionState;
    if (firstBlockOptionState.blockShorts != secondBlockOptionState.blockShorts ||
        firstBlockOptionState.blockPost != secondBlockOptionState.blockPost ||
        firstBlockOptionState.blockPlaylist != secondBlockOptionState.blockPlaylist ||
        firstBlockOptionState.blockMix != secondBlockOptionState.blockMix ||
        firstBlockOptionState.blockHorizontalShelf != secondBlockOptionState.blockHorizontalShelf ||
        firstBlockOptionState.blockFromYouTube != secondBlockOptionState.blockFromYouTube ||
        firstBlockOptionState.blockAdSupportedFreeMovie != secondBlockOptionState.blockAdSupportedFreeMovie ||
        firstBlockOptionState.blockCellDivider != secondBlockOptionState.blockCellDivider ||
        firstBlockOptionState.blockStation != secondBlockOptionState.blockStation) {
        return NO;
    }
    NTYTDirectOptionState *firstDirectOptionState = first.directOptionState;
    NTYTDirectOptionState *secondDirectOptionState = second.directOptionState;
    if (firstDirectOptionState.blockHomeChipBar != secondDirectOptionState.blockHomeChipBar ||
        firstDirectOptionState.blockSearchChipBar != secondDirectOptionState.blockSearchChipBar ||
        firstDirectOptionState.blockWatchPageChipBar != secondDirectOptionState.blockWatchPageChipBar ||
        firstDirectOptionState.blockSubscriptionTabChipBar != secondDirectOptionState.blockSubscriptionTabChipBar ||
        firstDirectOptionState.blockTopCornerRoundingBelowPlayer != secondDirectOptionState.blockTopCornerRoundingBelowPlayer ||
        firstDirectOptionState.blockPullToFullscreenGesture != secondDirectOptionState.blockPullToFullscreenGesture ||
        firstDirectOptionState.blockPortraitFullscreen != secondDirectOptionState.blockPortraitFullscreen) {
        return NO;
    }
    for (NTYTListDefinition *definition in NTYTListDefinition.allDefinitions) {
        NTYTStoredList *a = [first listForID:definition.listID];
        NTYTStoredList *b = [second listForID:definition.listID];
        if (![a.optionOverrides isEqualToDictionary:b.optionOverrides] ||
            a.ruleSequence.count != b.ruleSequence.count) {
            return NO;
        }
        for (NSUInteger index = 0; index < a.ruleSequence.count; index++) {
            NTYTStoredRule *left = a.ruleSequence[index];
            NTYTStoredRule *right = b.ruleSequence[index];
            if (![left.identifier isEqual:right.identifier] ||
                ![left.expression isEqualToString:right.expression]) {
                return NO;
            }
        }
    }
    return YES;
}

- (NTYTImportCommitResult *)commitPreparedImport:(NTYTPreparedImport *)prepared
                                confirmationToken:(NSUUID *)token {
    __block NTYTImportCommitResult *result;
    [self performSynchronous:^{
        NTYTSettingsLifecycleState state = self.internalLifecycleState;
        if (!prepared.settings || !prepared.snapshot) {
            NSError *error = [NSError errorWithDomain:NTYTSettingsStoreErrorDomain
                                                code:NTYTSettingsStoreErrorSerialization
                                            userInfo:nil];
            result = [[NTYTImportCommitResult alloc] initWithStatus:NTYTImportCommitStatusFailure
                                                               token:nil lifecycle:state error:error];
            return;
        }

        if (state != NTYTSettingsLifecycleStateAbsent &&
            ![token isEqual:self.destinationStateToken]) {
            result = [[NTYTImportCommitResult alloc]
                initWithStatus:NTYTImportCommitStatusConfirmationRequired
                         token:self.destinationStateToken lifecycle:state error:nil];
            return;
        }

        // No-op is assessed only after the latest destination is authorized.
        if (state == NTYTSettingsLifecycleStateSupportedValid &&
            [self settings:prepared.settings semanticallyEqualTo:self.committedSettings]) {
            result = [[NTYTImportCommitResult alloc] initWithStatus:NTYTImportCommitStatusNoChange
                                                               token:nil lifecycle:state error:nil];
            return;
        }

        NSError *commitError = nil;
        if (![self commitPreparedSettingsOnQueue:prepared.settings
                                         snapshot:prepared.snapshot
                                            error:&commitError]) {
            NTYTLog(@"[Settings] import disk commit failed: %@",
                    commitError.localizedDescription ?: @"<unknown>");
            result = [[NTYTImportCommitResult alloc] initWithStatus:NTYTImportCommitStatusFailure
                                                               token:nil lifecycle:state error:commitError];
            return;
        }
        result = [[NTYTImportCommitResult alloc] initWithStatus:NTYTImportCommitStatusSuccess
                                                           token:nil
                                                       lifecycle:self.internalLifecycleState
                                                           error:nil];
    }];
    return result;
}

- (NTYTExportCapture *)captureSettingsForExport {
    __block NTYTExportCapture *capture;
    [self performSynchronous:^{
        if (self.internalLifecycleState == NTYTSettingsLifecycleStateUnusable) {
            return;
        }
        capture = [[NTYTExportCapture alloc]
            initWithSettings:self.committedSettings sourceLifecycle:self.internalLifecycleState];
    }];
    return capture;
}

- (NTYTStoredSettings *)settingsByReplacingBlockOption:(NTYTBlockOptionID)optionID
                                               value:(BOOL)value {
    NTYTBlockOptionState *current = self.committedSettings.blockOptionState;
    NTYTBlockOptionState *blockOptionState = [[NTYTBlockOptionState alloc]
        initWithBlockShorts:optionID == NTYTBlockOptionIDShorts ? value : current.blockShorts
                 blockPost:optionID == NTYTBlockOptionIDPost ? value : current.blockPost
             blockPlaylist:optionID == NTYTBlockOptionIDPlaylist ? value : current.blockPlaylist
                  blockMix:optionID == NTYTBlockOptionIDMix ? value : current.blockMix
      blockHorizontalShelf:optionID == NTYTBlockOptionIDHorizontalShelf ? value : current.blockHorizontalShelf
          blockFromYouTube:optionID == NTYTBlockOptionIDFromYouTube ? value : current.blockFromYouTube
 blockAdSupportedFreeMovie:optionID == NTYTBlockOptionIDAdSupportedFreeMovie ? value : current.blockAdSupportedFreeMovie
          blockCellDivider:optionID == NTYTBlockOptionIDCellDivider ? value : current.blockCellDivider
              blockStation:optionID == NTYTBlockOptionIDStation ? value : current.blockStation];
    return [[NTYTStoredSettings alloc] initWithListStateMap:self.committedSettings.listStateMap
                                      blockOptionState:blockOptionState
                                     directOptionState:self.committedSettings.directOptionState];
}

- (NTYTStoredSettings *)settingsByReplacingDirectOption:(NTYTDirectOptionID)optionID
                                                value:(BOOL)value {
    NTYTDirectOptionState *current = self.committedSettings.directOptionState;
    NTYTDirectOptionState *directOptionState = [[NTYTDirectOptionState alloc]
                initWithBlockHomeChipBar:optionID == NTYTDirectOptionIDHomeChipBar ? value : current.blockHomeChipBar
                      blockSearchChipBar:optionID == NTYTDirectOptionIDSearchChipBar ? value : current.blockSearchChipBar
                   blockWatchPageChipBar:optionID == NTYTDirectOptionIDWatchPageChipBar ? value : current.blockWatchPageChipBar
             blockSubscriptionTabChipBar:optionID == NTYTDirectOptionIDSubscriptionTabChipBar ? value : current.blockSubscriptionTabChipBar
       blockTopCornerRoundingBelowPlayer:optionID == NTYTDirectOptionIDTopCornerRoundingBelowPlayer ? value : current.blockTopCornerRoundingBelowPlayer
            blockPullToFullscreenGesture:optionID == NTYTDirectOptionIDPullToFullscreenGesture ? value : current.blockPullToFullscreenGesture
                 blockPortraitFullscreen:optionID == NTYTDirectOptionIDPortraitFullscreen ? value : current.blockPortraitFullscreen];
    return [[NTYTStoredSettings alloc] initWithListStateMap:self.committedSettings.listStateMap
                                        blockOptionState:self.committedSettings.blockOptionState
                                       directOptionState:directOptionState];
}

- (NSUInteger)findRuleID:(NSUUID *)ruleID inRuleSequence:(NSArray<NTYTStoredRule *> *)ruleSequence {
    if (!ruleID) {
        return NSNotFound;
    }
    for (NSUInteger index = 0; index < ruleSequence.count; index++) {
        if ([ruleSequence[index].identifier isEqual:ruleID]) {
            return index;
        }
    }
    return NSNotFound;
}

- (BOOL)ruleSequence:(NSArray<NTYTStoredRule *> *)ruleSequence
    containExpressionDuplicate:(NSString *)expression
               excludingRuleID:(NSUUID *)excludedRuleID {
    NSString *comparison = [expression stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    for (NTYTStoredRule *rule in ruleSequence) {
        if (excludedRuleID && [rule.identifier isEqual:excludedRuleID]) {
            continue;
        }
        NSString *existing = [rule.expression stringByTrimmingCharactersInSet:
            [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([existing isEqualToString:comparison]) {
            return YES;
        }
    }
    return NO;
}

- (NTYTMutationResult *)validateExpression:(NSString *)expression
                                  identifier:(NSUUID *)identifier {
    if (![expression isKindOfClass:[NSString class]]) {
        return [NTYTMutationResult failureWithCode:NTYTMutationErrorInvalidExpression
                                           reason:NTYTMutationFailureReasonExpressionNotText
                                           underlyingError:nil];
    }
    NSError *parseError = nil;
    NTYTRuntimeRule *rule = [NTYTDSLParser parseExpression:expression
                                                identifier:identifier
                                                     error:&parseError];
    if (!rule) {
        return [NTYTMutationResult failureWithCode:NTYTMutationErrorInvalidExpression
                                           reason:NTYTMutationFailureReasonDSLParseFailed
                                  underlyingError:parseError];
    }
    return nil;
}

@end

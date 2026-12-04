#import "TouchPath.h"
#import <UIKit/UIKit.h>
#import <XCTest/XCTest.h>
#import <objc/message.h>

typedef id (*InitTouchFn)(id, SEL, CGPoint, NSTimeInterval);
typedef void (*PointFn)(id, SEL, CGPoint, NSTimeInterval);
typedef void (*OffsetFn)(id, SEL, NSTimeInterval);
typedef id (*InitRecordFn)(id, SEL, NSString *, NSInteger);
typedef void (*AddPathFn)(id, SEL, id);
typedef void (*SynthFn)(id, SEL, id, void (^)(BOOL, NSError *));
typedef BOOL (*SynthErrFn)(id, SEL, NSError **);

BOOL OBSynthesizeTouchPath(NSArray<NSValue *> *points, NSTimeInterval duration, NSString **error) {
    if (points.count < 2) { if (error) *error = @"need at least 2 points"; return NO; }
    Class pathCls = NSClassFromString(@"XCPointerEventPath");
    Class recCls = NSClassFromString(@"XCSynthesizedEventRecord");
    if (!pathCls || !recCls) { if (error) *error = @"XCPointerEventPath/XCSynthesizedEventRecord not found"; return NO; }

    SEL initTouch = NSSelectorFromString(@"initForTouchAtPoint:offset:");
    SEL moveTo = NSSelectorFromString(@"moveToPoint:atOffset:");
    SEL liftUp = NSSelectorFromString(@"liftUpAtOffset:");
    id path = [pathCls alloc];
    if (![path respondsToSelector:initTouch]) { if (error) *error = @"initForTouchAtPoint:offset: missing"; return NO; }
    NSTimeInterval step = duration / (NSTimeInterval)(points.count - 1);
    path = ((InitTouchFn)objc_msgSend)(path, initTouch, points[0].CGPointValue, 0);
    for (NSUInteger i = 1; i < points.count; i++) {
        if (![path respondsToSelector:moveTo]) { if (error) *error = @"moveToPoint:atOffset: missing"; return NO; }
        ((PointFn)objc_msgSend)(path, moveTo, points[i].CGPointValue, step * (NSTimeInterval)i);
    }
    ((OffsetFn)objc_msgSend)(path, liftUp, duration + 0.05);

    SEL initRec = NSSelectorFromString(@"initWithName:interfaceOrientation:");
    id record = [recCls alloc];
    if (![record respondsToSelector:initRec]) { if (error) *error = @"initWithName:interfaceOrientation: missing"; return NO; }
    record = ((InitRecordFn)objc_msgSend)(record, initRec, @"openboard-glide", (NSInteger)UIInterfaceOrientationPortrait);
    ((AddPathFn)objc_msgSend)(record, NSSelectorFromString(@"addPointerEventPath:"), path);

    // Preferred: the device's event synthesizer. Fallback: the record's own synthesize method.
    __block BOOL done = NO, ok = NO;
    __block NSError *err = nil;
    id synth = nil;
    @try { synth = [[XCUIDevice sharedDevice] valueForKey:@"eventSynthesizer"]; } @catch (NSException *e) { synth = nil; }
    SEL synthSel = NSSelectorFromString(@"synthesizeEvent:completion:");
    if (synth && [synth respondsToSelector:synthSel]) {
        ((SynthFn)objc_msgSend)(synth, synthSel, record, ^(BOOL success, NSError *e) { ok = success; err = e; done = YES; });
    } else if ([record respondsToSelector:NSSelectorFromString(@"synthesizeWithError:")]) {
        NSError *e = nil;
        ok = ((SynthErrFn)objc_msgSend)(record, NSSelectorFromString(@"synthesizeWithError:"), &e);
        err = e; done = YES;
    } else {
        if (error) *error = [NSString stringWithFormat:@"no synthesize entry point (synth=%@)", synth];
        return NO;
    }
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:duration + 15];
    while (!done && [deadline timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
    if (!done) { if (error) *error = @"synthesizer did not complete"; return NO; }
    if (!ok && error) *error = [NSString stringWithFormat:@"synthesize failed: %@", err];
    return ok;
}

BOOL OBSynthesizeTaps(NSArray<NSValue *> *points, NSTimeInterval interval, NSString **error) {
    if (points.count < 1) { if (error) *error = @"need at least 1 point"; return NO; }
    Class pathCls = NSClassFromString(@"XCPointerEventPath");
    Class recCls = NSClassFromString(@"XCSynthesizedEventRecord");
    if (!pathCls || !recCls) { if (error) *error = @"XCPointerEventPath/XCSynthesizedEventRecord not found"; return NO; }
    SEL initTouch = NSSelectorFromString(@"initForTouchAtPoint:offset:");
    SEL liftUp = NSSelectorFromString(@"liftUpAtOffset:");
    SEL initRec = NSSelectorFromString(@"initWithName:interfaceOrientation:");
    id record = [recCls alloc];
    if (![record respondsToSelector:initRec]) { if (error) *error = @"initWithName:interfaceOrientation: missing"; return NO; }
    record = ((InitRecordFn)objc_msgSend)(record, initRec, @"openboard-taps", (NSInteger)UIInterfaceOrientationPortrait);
    for (NSUInteger i = 0; i < points.count; i++) {
        NSTimeInterval start = interval * (NSTimeInterval)i;
        id path = [pathCls alloc];
        if (![path respondsToSelector:initTouch]) { if (error) *error = @"initForTouchAtPoint:offset: missing"; return NO; }
        path = ((InitTouchFn)objc_msgSend)(path, initTouch, points[i].CGPointValue, start);
        ((OffsetFn)objc_msgSend)(path, liftUp, start + 0.06);
        ((AddPathFn)objc_msgSend)(record, NSSelectorFromString(@"addPointerEventPath:"), path);
    }
    __block BOOL done = NO, ok = NO;
    __block NSError *err = nil;
    id synth = nil;
    @try { synth = [[XCUIDevice sharedDevice] valueForKey:@"eventSynthesizer"]; } @catch (NSException *e) { synth = nil; }
    SEL synthSel = NSSelectorFromString(@"synthesizeEvent:completion:");
    if (synth && [synth respondsToSelector:synthSel]) {
        ((SynthFn)objc_msgSend)(synth, synthSel, record, ^(BOOL success, NSError *e) { ok = success; err = e; done = YES; });
    } else if ([record respondsToSelector:NSSelectorFromString(@"synthesizeWithError:")]) {
        NSError *e = nil;
        ok = ((SynthErrFn)objc_msgSend)(record, NSSelectorFromString(@"synthesizeWithError:"), &e);
        err = e; done = YES;
    } else {
        if (error) *error = @"no synthesize entry point";
        return NO;
    }
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:interval * points.count + 15];
    while (!done && [deadline timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
    if (!done) { if (error) *error = @"synthesizer did not complete"; return NO; }
    if (!ok && error) *error = [NSString stringWithFormat:@"synthesize failed: %@", err];
    return ok;
}


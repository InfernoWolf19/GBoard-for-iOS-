#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

/// Plays ONE finger down -> through every point -> up as a single continuous touch (what a glide/swipe typing
/// gesture is). XCUITest's public API only offers straight two-point drags, so this uses the private
/// XCPointerEventPath / XCSynthesizedEventRecord classes that XCTest itself uses (test-only code, never shipped).
/// Points are in screen coordinates. Returns NO and fills `error` when the synthesizer is unavailable.
FOUNDATION_EXPORT BOOL OBSynthesizeTouchPath(NSArray<NSValue *> * _Nonnull points, NSTimeInterval duration, NSString * _Nullable * _Nullable error);

/// Synthesizes separate quick taps at `points[i]`, starting `interval` seconds apart, as ONE event record so the
/// spacing is exact (XCUIElement.tap() waits for the app to settle between taps, which can take > 1 s on CI).
FOUNDATION_EXPORT BOOL OBSynthesizeTaps(NSArray<NSValue *> * _Nonnull points, NSTimeInterval interval, NSString * _Nullable * _Nullable error);


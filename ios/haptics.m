// Haptics for the game, with Core Haptics (see src/haptics.odin). The Odin
// side calls these three C functions; everything runs on the main thread
// (SDL's main callbacks run there on iOS).
//
// Each haptic is one transient: a single short click with an intensity
// (0..1) and a sharpness (0 dull, 1 crisp). The engine is started on first
// use, stopped while the app is in the background, and started again if
// the system stops or resets it (an audio interruption, say).

#import <CoreHaptics/CoreHaptics.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdbool.h>

static CHHapticEngine *engine;
static BOOL running;
static BOOL paused;
static id<CHHapticAdvancedPatternPlayer> rumble; // the black hole rumble
static BOOL rumbling;
static float rumble_sent; // the level last sent, to skip repeats

static void start_engine(void) {
    if (engine == nil || running || paused) return;
    NSError *err = nil;
    if ([engine startAndReturnError:&err]) {
        running = YES;
    } else {
        NSLog(@"haptics: can't start: %@", err);
    }
}

void tm_haptics_init(void) {
    if (engine != nil) return;
    if (!CHHapticEngine.capabilitiesForHardware.supportsHaptics) {
        NSLog(@"haptics: not supported on this device");
        return;
    }
    NSError *err = nil;
    engine = [[CHHapticEngine alloc] initAndReturnError:&err];
    if (engine == nil) {
        NSLog(@"haptics: no engine: %@", err);
        return;
    }
    engine.playsHapticsOnly = YES; // no audio: our own mixer plays the sounds
    engine.stoppedHandler = ^(CHHapticEngineStoppedReason reason) {
        running = NO; // started again on the next haptic
        rumbling = NO;
    };
    engine.resetHandler = ^{
        // A reset throws away every player; make the rumble's again.
        running = NO;
        rumbling = NO;
        rumble = nil;
        start_engine();
    };
    start_engine();
}

void tm_haptics_pause(bool p) {
    paused = p;
    if (engine == nil) return;
    if (p) {
        [engine stopWithCompletionHandler:nil];
        running = NO;
        rumbling = NO;
    } else {
        start_engine();
    }
}

void tm_haptic(float intensity, float sharpness) {
    if (engine == nil || paused) return;
    start_engine();
    if (!running) return;
    NSError *err = nil;
    CHHapticEventParameter *i = [[CHHapticEventParameter alloc]
        initWithParameterID:CHHapticEventParameterIDHapticIntensity value:intensity];
    CHHapticEventParameter *s = [[CHHapticEventParameter alloc]
        initWithParameterID:CHHapticEventParameterIDHapticSharpness value:sharpness];
    CHHapticEvent *ev = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticTransient
        parameters:@[i, s] relativeTime:0];
    CHHapticPattern *pattern = [[CHHapticPattern alloc] initWithEvents:@[ev] parameters:@[] error:&err];
    if (pattern == nil) return;
    id<CHHapticPatternPlayer> player = [engine createPlayerWithPattern:pattern error:&err];
    if (player == nil) return;
    [player startAtTime:CHHapticTimeImmediate error:&err];
}

// The black hole rumble: one continuous event, looped, whose strength is
// steered every frame with a dynamic parameter. 0 stops it. The event's own
// intensity is the most the rumble can reach (the game asks for 0.32 at
// rumble_strength 2).
#define RUMBLE_BASE 0.4f

void tm_haptic_rumble(float intensity, float sharpness) {
    if (engine == nil) return;
    if (intensity <= 0.001f || paused) {
        if (rumbling) {
            [rumble stopAtTime:CHHapticTimeImmediate error:nil];
            rumbling = NO;
        }
        return;
    }
    start_engine();
    if (!running) return;
    NSError *err = nil;
    if (rumble == nil) {
        CHHapticEventParameter *i = [[CHHapticEventParameter alloc]
            initWithParameterID:CHHapticEventParameterIDHapticIntensity value:RUMBLE_BASE];
        CHHapticEventParameter *s = [[CHHapticEventParameter alloc]
            initWithParameterID:CHHapticEventParameterIDHapticSharpness value:sharpness];
        CHHapticEvent *ev = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticContinuous
            parameters:@[i, s] relativeTime:0 duration:10];
        CHHapticPattern *pattern = [[CHHapticPattern alloc] initWithEvents:@[ev] parameters:@[] error:&err];
        if (pattern == nil) return;
        rumble = [engine createAdvancedPlayerWithPattern:pattern error:&err];
        if (rumble == nil) return;
        rumble.loopEnabled = YES;
    }
    // The control multiplies the event's own intensity (RUMBLE_BASE), so
    // the level is intensity / RUMBLE_BASE. It goes in before the start as
    // well as after, so the rumble never starts with a jolt at full base.
    float control = fminf(intensity / RUMBLE_BASE, 1.0f);
    CHHapticDynamicParameter *level = [[CHHapticDynamicParameter alloc]
        initWithParameterID:CHHapticDynamicParameterIDHapticIntensityControl value:control relativeTime:0];
    if (!rumbling) {
        [rumble sendParameters:@[level] atTime:CHHapticTimeImmediate error:&err];
        if (![rumble startAtTime:CHHapticTimeImmediate error:&err]) return;
        rumbling = YES;
        rumble_sent = -1;
    }
    if (fabsf(control - rumble_sent) < 0.01f) return;
    rumble_sent = control;
    [rumble sendParameters:@[level] atTime:CHHapticTimeImmediate error:&err];
}

#import <Cocoa/Cocoa.h>
#import <AudioToolbox/AudioToolbox.h>
#include <stdio.h>
#define BOOL EMU_BOOL
#include "emulator.h"
#include "z80.h"
#undef BOOL

static const NSInteger kCyclesPerTick = 10000;

static OSStatus EmulatorAudioRender(void *refCon, AudioUnitRenderActionFlags *flags,
	const AudioTimeStamp *timestamp, UInt32 bus, UInt32 frames, AudioBufferList *bufferList)
{
	(void)flags;
	(void)timestamp;
	(void)bus;
	if(!bufferList || bufferList->mNumberBuffers == 0) return noErr;
	EMUAudioRender((Emulator *)refCon, (float *)bufferList->mBuffers[0].mData, frames, 44100);
	return noErr;
}
static const u8 kSequencerKeyIds[] = {0, 1, 2, 3, 4, 5, 6, 7};

@class PianoView;

@protocol PianoViewTarget <NSObject>
- (void)pianoView:(PianoView *)piano pressMidi:(NSUInteger)midi;
- (void)pianoView:(PianoView *)piano releaseMidi:(NSUInteger)midi;
@end

@interface PianoView : NSView
@property(nonatomic, assign) id<PianoViewTarget> target;
@property(nonatomic, assign) NSUInteger mouseMidi;
@property(nonatomic, strong) NSMutableIndexSet *keyboardMidis;
@end

@implementation PianoView
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)becomeFirstResponder { return YES; }

- (NSUInteger)midiAtPoint:(NSPoint)point
{
	const NSUInteger firstMidi = 0;
	const NSUInteger lastMidi = 48;
	const CGFloat whiteWidth = 1.0 * self.bounds.size.width / 29.0;
	const CGFloat blackWidth = whiteWidth * 0.58;
	const CGFloat blackHeight = self.bounds.size.height * 0.62;
	const NSUInteger blackSemitones[] = {1, 3, 6, 8, 10};

	if (point.y >= self.bounds.size.height - blackHeight) {
		for (NSUInteger midi = firstMidi + 1; midi <= lastMidi; ++midi) {
			NSUInteger semitone = midi % 12;
			BOOL isBlack = NO;
			for (NSUInteger i = 0; i < 5; ++i) if (semitone == blackSemitones[i]) isBlack = YES;
			if (!isBlack) continue;
			NSUInteger whiteBefore = 0;
			for (NSUInteger n = firstMidi; n < midi; ++n)
				if (n % 12 == 0 || n % 12 == 2 || n % 12 == 4 || n % 12 == 5 || n % 12 == 7 || n % 12 == 9 || n % 12 == 11)
					whiteBefore++;
			CGFloat center = whiteBefore * whiteWidth;
			if (point.x >= center - blackWidth / 2.0 && point.x <= center + blackWidth / 2.0)
				return midi;
		}
	}

	NSUInteger white = MIN((NSUInteger)(point.x / whiteWidth), 28);
	NSUInteger midi = firstMidi;
	for (NSUInteger n = firstMidi; n <= lastMidi; ++n) {
		if (n % 12 == 0 || n % 12 == 2 || n % 12 == 4 || n % 12 == 5 || n % 12 == 7 || n % 12 == 9 || n % 12 == 11) {
			if (white == 0) return n;
			white--;
		}
	}
	return midi;
}

- (void)drawRect:(NSRect)dirtyRect
{
	(void)dirtyRect;
	const CGFloat whiteWidth = self.bounds.size.width / 29.0;
	const CGFloat blackWidth = whiteWidth * 0.58;
	const CGFloat blackHeight = self.bounds.size.height * 0.62;
	const NSUInteger blackSemitones[] = {1, 3, 6, 8, 10};
	NSBezierPath *whiteKeys = [NSBezierPath bezierPath];
	for (NSUInteger midi = 0, white = 0; midi <= 48; ++midi) {
		NSUInteger semitone = midi % 12;
		BOOL isBlack = NO;
		for (NSUInteger i = 0; i < 5; ++i) if (semitone == blackSemitones[i]) isBlack = YES;
		if (!isBlack) {
			[whiteKeys appendBezierPathWithRect:NSMakeRect(white * whiteWidth, 0, whiteWidth, self.bounds.size.height)];
			white++;
		}
	}
	[[NSColor colorWithWhite:0.96 alpha:1.0] setFill];
	[whiteKeys fill];
	[[NSColor colorWithWhite:0.25 alpha:1.0] setStroke];
	[whiteKeys stroke];
	NSUInteger white = 0;
	for (NSUInteger midi = 0; midi <= 48; ++midi) {
		NSUInteger semitone = midi % 12;
		BOOL isWhite = semitone == 0 || semitone == 2 || semitone == 4 || semitone == 5 || semitone == 7 || semitone == 9 || semitone == 11;
		if (!isWhite) continue;
		if (midi == self.mouseMidi || [self.keyboardMidis containsIndex:midi]) {
			[[NSColor colorWithCalibratedRed:0.95 green:0.45 blue:0.08 alpha:1.0] setFill];
			[NSBezierPath fillRect:NSMakeRect(white * whiteWidth, 0, whiteWidth, self.bounds.size.height)];
		}
		white++;
	}

	for (NSUInteger midi = 1; midi <= 48; ++midi) {
		NSUInteger semitone = midi % 12;
		BOOL isBlack = NO;
		for (NSUInteger i = 0; i < 5; ++i) if (semitone == blackSemitones[i]) isBlack = YES;
		if (!isBlack) continue;
		NSUInteger whiteBefore = 0;
		for (NSUInteger n = 0; n < midi; ++n)
			if (n % 12 == 0 || n % 12 == 2 || n % 12 == 4 || n % 12 == 5 || n % 12 == 7 || n % 12 == 9 || n % 12 == 11)
				whiteBefore++;
		CGFloat x = whiteBefore * whiteWidth - blackWidth / 2.0;
		BOOL pressed = midi == self.mouseMidi || [self.keyboardMidis containsIndex:midi];
		[(pressed ? [NSColor colorWithCalibratedRed:0.95 green:0.45 blue:0.08 alpha:1.0] : [NSColor colorWithWhite:0.08 alpha:1.0]) setFill];
		NSRect key = NSMakeRect(x, self.bounds.size.height - blackHeight, blackWidth, blackHeight);
		[NSBezierPath fillRect:key];
	}
}

- (void)mouseDown:(NSEvent *)event
{
	[self.window makeFirstResponder:self];
	NSUInteger midi = [self midiAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
	self.mouseMidi = midi;
	[self.target pianoView:self pressMidi:midi];
	[self setNeedsDisplay:YES];
}

- (void)mouseUp:(NSEvent *)event
{
	(void)event;
	[self.target pianoView:self releaseMidi:self.mouseMidi];
	self.mouseMidi = NSNotFound;
	[self setNeedsDisplay:YES];
}

- (NSUInteger)midiForKeyEvent:(NSEvent *)event
{
	NSString *keys = @"awsedftgyhujkolp;";
	NSString *character = event.charactersIgnoringModifiers.lowercaseString;
	NSUInteger index = [keys rangeOfString:character].location;
	return index == NSNotFound ? NSNotFound : 24 + index;
}

- (void)keyDown:(NSEvent *)event
{
	if (event.isARepeat) return;
	NSUInteger midi = [self midiForKeyEvent:event];
	if (midi != NSNotFound && midi <= 48) {
		if ([self.keyboardMidis containsIndex:midi]) return;
		[self.keyboardMidis addIndex:midi];
		[self.target pianoView:self pressMidi:midi];
		[self setNeedsDisplay:YES];
	} else [super keyDown:event];
}

- (void)keyUp:(NSEvent *)event
{
	NSUInteger midi = [self midiForKeyEvent:event];
	if (midi != NSNotFound && [self.keyboardMidis containsIndex:midi]) {
		[self.target pianoView:self releaseMidi:midi];
		[self.keyboardMidis removeIndex:midi];
		[self setNeedsDisplay:YES];
	} else [super keyUp:event];
}
@end

@interface FrontPanelView : NSView
@property(nonatomic, assign) Emulator *emulator;
@property(nonatomic, assign) BOOL loaded;
@end

@implementation FrontPanelView
- (void)drawRect:(NSRect)dirtyRect
{
	(void)dirtyRect;
	[[NSColor colorWithCalibratedRed:0.08 green:0.09 blue:0.10 alpha:1.0] setFill];
	NSRectFill(self.bounds);
	NSDictionary *attrs = @{NSFontAttributeName: [NSFont systemFontOfSize:13 weight:NSFontWeightMedium],
		NSForegroundColorAttributeName: [NSColor colorWithWhite:0.85 alpha:1.0]};
	[@"E-MU EMULATOR I" drawAtPoint:NSMakePoint(28, NSMaxY(self.bounds) - 42) withAttributes:attrs];
	NSArray *names = @[@"T/F", @"SUS UPR", @"SUS LWR", @"DYN", @"MOD LWR", @"SWAP",
		@"PUT", @"GET UPR", @"GET LWR", @"MOD UPR", @"SPLITE", @"OVLITE"];
	const u16 masks[] = {LED_TF, LED_SUS_UPR, LED_SUS_LWR, LED_DYN, LED_MOD_LWR, LED_SWAP,
		LED_PUT, LED_GET_UPR, LED_GET_LWR, LED_MOD_UPR, LED_SPLITE, LED_OVLITE};
	u16 leds = self.loaded && self.emulator ? EMUGetLEDs(self.emulator) : 0;
	for (NSUInteger i = 0; i < names.count; ++i) {
		CGFloat x = 30 + (i % 6) * 100;
		CGFloat y = NSMaxY(self.bounds) - 90 - (i / 6) * 48;
		/* The front-panel LED lines are active-low. */
		BOOL on = (leds & masks[i]) == 0;
		[(on ? [NSColor colorWithCalibratedRed:1.0 green:0.32 blue:0.08 alpha:1.0]
			: [NSColor colorWithCalibratedRed:0.18 green:0.07 blue:0.03 alpha:1.0]) setFill];
		[[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x, y, 14, 14)] fill];
		[names[i] drawAtPoint:NSMakePoint(x + 22, y - 1) withAttributes:attrs];
	}
	NSDictionary *small = @{NSFontAttributeName: [NSFont systemFontOfSize:12],
		NSForegroundColorAttributeName: [NSColor colorWithWhite:0.55 alpha:1.0]};
	NSString *message = self.loaded ? @"Floppy loaded — use the keyboard buttons below" : @"Open a bootable Emulator I floppy image to begin";
	[message drawAtPoint:NSMakePoint(30, 38) withAttributes:small];
}
@end

@interface AppDelegate : NSObject <NSApplicationDelegate, PianoViewTarget>
@property(nonatomic, strong) NSWindow *window;
@property(nonatomic, strong) FrontPanelView *panel;
@property(nonatomic, strong) PianoView *piano;
@property(nonatomic, strong) NSArray *sequencerButtons;
@property(nonatomic, strong) NSArray *functionButtons;
@property(nonatomic, strong) NSTextField *status;
@property(nonatomic, strong) NSButton *runButton;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) NSString *logPath;
@property(nonatomic, assign) AudioUnit audioUnit;
@property(nonatomic, assign) Emulator *emulator;
@property(nonatomic, assign) Z80 *z80;
@property(nonatomic, assign) BOOL loaded;
@property(nonatomic, assign) BOOL running;
@end

@implementation AppDelegate {
	Emulator _emu;
	Z80 _cpu;
	BOOL _loggedVoiceActive[8];
	BOOL _loggedVoiceLooping[8];
	u32 _loggedVoiceAddress[8];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification
{
	(void)notification;
	self.logPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"emulator-i.log"];
	freopen(self.logPath.fileSystemRepresentation, "w", stdout);
	setvbuf(stdout, NULL, _IOLBF, 0);
	self.emulator = &_emu;
	self.z80 = &_cpu;
	memset(self.emulator, 0, sizeof(*self.emulator));
	memset(self.z80, 0, sizeof(*self.z80));
	[self startAudio];
	[self buildMenu];
	[self buildWindow];
}

- (void)startAudio
{
	AudioComponentDescription description = {
		.componentType = kAudioUnitType_Output,
		.componentSubType = kAudioUnitSubType_DefaultOutput,
		.componentManufacturer = kAudioUnitManufacturer_Apple,
		.componentFlags = 0,
		.componentFlagsMask = 0
	};
	AudioComponent component = AudioComponentFindNext(NULL, &description);
	if(!component || AudioComponentInstanceNew(component, &_audioUnit) != noErr) {
		printf("Audio output unavailable\n");
		return;
	}
	AudioStreamBasicDescription format = {
		.mSampleRate = 44100,
		.mFormatID = kAudioFormatLinearPCM,
		.mFormatFlags = kAudioFormatFlagsNativeFloatPacked,
		.mBytesPerPacket = sizeof(float) * 2,
		.mFramesPerPacket = 1,
		.mBytesPerFrame = sizeof(float) * 2,
		.mChannelsPerFrame = 2,
		.mBitsPerChannel = 32
	};
	AudioUnitSetProperty(_audioUnit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, sizeof(format));
	AURenderCallbackStruct callback = {.inputProc = EmulatorAudioRender, .inputProcRefCon = self.emulator};
	AudioUnitSetProperty(_audioUnit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback, sizeof(callback));
	if(AudioUnitInitialize(_audioUnit) != noErr || AudioOutputUnitStart(_audioUnit) != noErr) {
		printf("Audio output initialization failed\n");
		AudioComponentInstanceDispose(_audioUnit);
		_audioUnit = NULL;
	}
}

- (void)stopAudio
{
	if(!_audioUnit) return;
	AudioOutputUnitStop(_audioUnit);
	AudioUnitUninitialize(_audioUnit);
	AudioComponentInstanceDispose(_audioUnit);
	_audioUnit = NULL;
}

- (void)buildMenu
{
	NSMenu *mainMenu = [[NSMenu alloc] initWithTitle:@"Main Menu"];
	NSMenuItem *applicationItem = [[NSMenuItem alloc] initWithTitle:@"Emulator I" action:nil keyEquivalent:@""];
	NSMenu *applicationMenu = [[NSMenu alloc] initWithTitle:@"Emulator I"];
	NSMenuItem *quitItem = [[NSMenuItem alloc] initWithTitle:@"Quit Emulator I"
		action:@selector(quit:) keyEquivalent:@"q"];
	quitItem.keyEquivalentModifierMask = NSEventModifierFlagCommand;
	[applicationMenu addItem:quitItem];
	applicationItem.submenu = applicationMenu;
	[mainMenu addItem:applicationItem];
	[NSApp setMainMenu:mainMenu];
}

- (void)buildWindow
{
	self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 760, 560)
		styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
		backing:NSBackingStoreBuffered defer:NO];
	self.window.title = @"Emulator I";
	[self.window center];
	NSView *content = self.window.contentView;
	self.panel = [[FrontPanelView alloc] initWithFrame:NSMakeRect(0, 190, 760, 370)];
	self.panel.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
	[content addSubview:self.panel];

	NSButton *open = [NSButton buttonWithTitle:@"Open Floppy…" target:self action:@selector(openFloppy:)];
	open.frame = NSMakeRect(30, 145, 125, 30);
	[content addSubview:open];
	self.runButton = [NSButton buttonWithTitle:@"Start" target:self action:@selector(toggleRun:)];
	self.runButton.frame = NSMakeRect(165, 145, 90, 30);
	self.runButton.enabled = NO;
	[content addSubview:self.runButton];
	self.status = [NSTextField labelWithString:@"No floppy image loaded"];
	self.status.frame = NSMakeRect(275, 150, 170, 20);
	self.status.textColor = [NSColor secondaryLabelColor];
	[content addSubview:self.status];
	NSButton *log = [NSButton buttonWithTitle:@"Open Log…" target:self action:@selector(openLog:)];
	log.frame = NSMakeRect(455, 145, 95, 30);
	[content addSubview:log];
	NSButton *quit = [NSButton buttonWithTitle:@"Quit" target:self action:@selector(quit:)];
	quit.frame = NSMakeRect(560, 145, 90, 30);
	[content addSubview:quit];

	self.piano = [[PianoView alloc] initWithFrame:NSMakeRect(30, 82, 700, 54)];
	self.piano.target = self;
	self.piano.mouseMidi = NSNotFound;
	self.piano.keyboardMidis = [NSMutableIndexSet indexSet];
	[content addSubview:self.piano];

	NSTextField *sequencerLabel = [NSTextField labelWithString:@"SEQUENCER"];
	sequencerLabel.frame = NSMakeRect(30, 55, 90, 18);
	sequencerLabel.textColor = [NSColor secondaryLabelColor];
	[content addSubview:sequencerLabel];
	NSArray *sequencerLabels = @[@"A", @"GET SEQ", @"SEQ 1", @"SEQ 2", @"B", @"STORE", @"RECALL", @"STOP"];
	NSMutableArray *buttons = [NSMutableArray arrayWithCapacity:sequencerLabels.count];
	for (NSUInteger i = 0; i < sequencerLabels.count; ++i) {
		NSButton *button = [NSButton buttonWithTitle:sequencerLabels[i] target:self action:@selector(pressSequencerButton:)];
		button.tag = kSequencerKeyIds[i];
		button.frame = NSMakeRect(130 + i * 76, 20, 70, 30);
		button.enabled = NO;
		[content addSubview:button];
		[buttons addObject:button];
	}
	self.sequencerButtons = buttons;

	NSArray *functionLabels = @[@"DYNAMIC ALLOC", @"VIBRATO LOWER", @"VIBRATO UPPER",
		@"S/F LOWER", @"S/F UPPER", @"TRUNCATE FILTER"];
	const u8 functionKeys[] = {KEY_DYN, KEY_MOD_LWR, KEY_MOD_UPR, KEY_SUS_LWR, KEY_SUS_UPR, KEY_TF};
	buttons = [NSMutableArray arrayWithCapacity:functionLabels.count];
	for (NSUInteger i = 0; i < functionLabels.count; ++i) {
		NSButton *button = [NSButton buttonWithTitle:functionLabels[i] target:self action:@selector(pressFunctionButton:)];
		button.tag = functionKeys[i];
		button.frame = NSMakeRect(30 + i * 120, 180, 112, 26);
		button.font = [NSFont systemFontOfSize:10 weight:NSFontWeightMedium];
		button.enabled = NO;
		[content addSubview:button];
		[buttons addObject:button];
	}
	self.functionButtons = buttons;
	[self.window makeKeyAndOrderFront:nil];
}

- (void)openLog:(id)sender
{
	(void)sender;
	fflush(stdout);
	[[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:self.logPath]];
}

- (void)openFloppy:(id)sender
{
	(void)sender;
	NSOpenPanel *open = [NSOpenPanel openPanel];
	open.canChooseFiles = YES;
	open.canChooseDirectories = NO;
	open.allowsMultipleSelection = NO;
	[open beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
		if (response == NSModalResponseOK) [self loadFloppy:open.URL.path];
	}];
}

- (void)loadFloppy:(NSString *)path
{
	NSString *rom = [[NSBundle mainBundle] pathForResource:@"820816-0181" ofType:@"bin"];
	if (!rom) rom = @"roms/820816-0181.bin";
	EMUInit(self.emulator, self.z80, rom.UTF8String);
	EMULoadFloppy(self.emulator, path.UTF8String);
	BOOL valid = NO;
	for (NSUInteger i = 0; i < 0x100; ++i)
		if (self.emulator->fdd.data[i] != 0) { valid = YES; break; }
	if (!valid) {
		self.status.stringValue = @"Invalid floppy image (no OS found)";
		return;
	}
	memset(self.z80, 0, sizeof(*self.z80));
	self.z80->context = self.emulator;
	self.z80->read = z80read;
	self.z80->write = z80write;
	self.z80->in = z80in;
	self.z80->out = z80out;
	self.z80->int_data = z80int;
	z80_power(self.z80, TRUE);
	z80_reset(self.z80);
	self.loaded = YES;
	self.runButton.enabled = YES;
	for (NSButton *button in self.sequencerButtons) button.enabled = YES;
	for (NSButton *button in self.functionButtons) button.enabled = YES;
	self.status.stringValue = [NSString stringWithFormat:@"Loaded %@", path.lastPathComponent];
	self.panel.emulator = self.emulator;
	self.panel.loaded = YES;
	[self.panel setNeedsDisplay:YES];
}

- (void)toggleRun:(id)sender
{
	(void)sender;
	self.running = !self.running;
	self.runButton.title = self.running ? @"Pause" : @"Start";
	if (self.running)
		self.timer = [NSTimer scheduledTimerWithTimeInterval:0.016 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
	else {
		[self.timer invalidate];
		self.timer = nil;
	}
}

- (void)quit:(id)sender
{
	(void)sender;
	[self.timer invalidate];
	self.timer = nil;
	[self stopAudio];
	[NSApp terminate:nil];
}

- (void)tick:(NSTimer *)timer
{
	(void)timer;
	for (NSInteger i = 0; i < kCyclesPerTick; ++i) {
		z80_run(self.z80, 1);
		EMUStep(self.emulator);
	}
	for (unsigned int ch = 0; ch < 8; ++ch) {
		EMUVoice *voice = &self.emulator->voice[ch];
		if ((voice->active != _loggedVoiceActive[ch] || voice->looping != _loggedVoiceLooping[ch] ||
		     voice->sample_addr != _loggedVoiceAddress[ch]) &&
		    (voice->active || _loggedVoiceActive[ch])) {
			unsigned int dmacs = ch / 2;
			unsigned int dmach = ch % 2 ? 2 : 0;
			DMACH *start = &self.emulator->dma[dmacs].channel[dmach];
			DMACH *loop = &self.emulator->dma[dmacs].channel[dmach + 1];
			printf("AUDIO VOICE %u %s looping=%u addr=%05X len=%04X loop=%05X:%04X ctrl=%02X startDMA=%04X:%04X loopDMA=%04X:%04X\n",
				ch, voice->active ? "ON" : "OFF", voice->looping, voice->sample_addr, voice->sample_length,
				voice->loop_addr, voice->loop_length, self.emulator->channel_cfg_h[ch],
				start->addr, start->wc, loop->addr, loop->wc);
			_loggedVoiceActive[ch] = voice->active;
			_loggedVoiceLooping[ch] = voice->looping;
			_loggedVoiceAddress[ch] = voice->sample_addr;
		}
	}
	self.status.stringValue = [NSString stringWithFormat:@"PC %04X | LEDs %04X",
		self.z80->state.pc, EMUGetLEDs(self.emulator)];
	[self.panel setNeedsDisplay:YES];
}

- (void)pianoView:(PianoView *)piano pressMidi:(NSUInteger)midi
{
	(void)piano;
	if (self.loaded) {
		u8 key = EMUKeyboardToKey((u8)midi);
		printf("PIANO DOWN midi=%lu key=%02X\n", (unsigned long)midi, key);
		EMUPressKey(self.emulator, key);
	}
}

- (void)pianoView:(PianoView *)piano releaseMidi:(NSUInteger)midi
{
	(void)piano;
	if (self.loaded) {
		u8 key = EMUKeyboardToKey((u8)midi);
		printf("PIANO UP midi=%lu key=%02X\n", (unsigned long)midi, key);
		EMUReleaseKey(self.emulator, key);
	}
}

- (void)pressSequencerButton:(NSButton *)button
{
	if (!self.loaded) return;
	u8 key = (u8)button.tag;
	EMUPressKey(self.emulator, key);
	[self tick:nil];
	EMUReleaseKey(self.emulator, key);
}

- (void)pressFunctionButton:(NSButton *)button
{
	if (!self.loaded) return;
	u8 key = (u8)button.tag;
	EMUPressKey(self.emulator, key);
	[self tick:nil];
	EMUReleaseKey(self.emulator, key);
}
@end

int main(int argc, const char *argv[])
{
	@autoreleasepool {
		NSApplication *app = [NSApplication sharedApplication];
		AppDelegate *delegate = [AppDelegate new];
		app.delegate = delegate;
		[app setActivationPolicy:NSApplicationActivationPolicyRegular];
		[app activateIgnoringOtherApps:YES];
		return NSApplicationMain(argc, argv);
	}
}

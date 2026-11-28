#import <Cocoa/Cocoa.h>
#import <GraphSketcherModel/RSGraphEditor.h>

// Documents whose text uses font families that aren't installed (-[RSGraph missingFontFamilies]).
// Opening one never changes its fonts: the text is shown in a substitute and saved with its own
// families. The document window shows RSMissingFontsBar at the top of the canvas, the Style inspector
// marks the font of the selected text "(missing)", and Replace Fonts… maps each missing family to an
// installed one in one undo step. Nothing is drawn on the canvas or in exports.

@class RSGraph, RSGraphElement;

// "This document uses fonts that aren't installed: A, B. They're shown in Helvetica." (one family:
// "uses a font that isn't installed: A. It's shown in Helvetica."). Families sorted as the Finder sorts.
NSString *RSMissingFontsMessage(NSDictionary *missingFamilies);
// The missing family used by the selected text (a label, the tick labels of an axis, or the first
// label of a group that has one), or nil.
NSString *RSMissingFontFamilyOfElement(RSGraphElement *element);
// Installed families offered as replacements, sorted; hidden system families (".…") left out.
NSArray *RSInstalledFontFamilies(void);

// The bar: a warning symbol, the message and two buttons. Native controls on a header material, so it
// follows light and dark appearance; the buttons are in the window's key view loop.
extern const CGFloat RSMissingFontsBarTintAlpha;  // the system-yellow wash over the bar's material

@interface RSMissingFontsBar : NSView
@property(nonatomic, copy) NSDictionary *missingFamilies;  // family -> family it is shown in
@property(nonatomic, readonly) NSTextField *messageField;
@property(nonatomic, readonly) NSButton *replaceButton;    // action -replaceMissingFonts:, target nil
@property(nonatomic, readonly) NSButton *dismissButton;    // action -dismissMissingFontsBar:, target nil
- (CGFloat)heightForWidth:(CGFloat)width;
@end

// The Replace Fonts sheet: one row per missing family with a pop-up of installed families (the
// substitute it is shown in is selected first), Cancel (Esc) and Replace (Return).
@interface RSReplaceFontsSheet : NSObject
- (instancetype)initWithMissingFamilies:(NSDictionary *)missingFamilies;
@property(nonatomic, readonly) NSWindow *window;
@property(nonatomic, readonly) NSDictionary *popUpButtons;  // missing family -> its NSPopUpButton
// Missing family -> the installed family chosen for it.
@property(nonatomic, readonly) NSDictionary *replacements;
- (void)beginSheetModalForWindow:(NSWindow *)window completionHandler:(void (^)(NSDictionary *replacements))handler;  // nil when cancelled
- (IBAction)replace:(id)sender;
- (IBAction)cancel:(id)sender;
@end

@interface RSGraphEditor (RSMissingFonts)
// Gives every run of text that uses one of the missing families (keys) the installed family it maps to,
// keeping each run's size and, as far as the family allows, its weight and italic. One undo step,
// "Replace Fonts". Returns NO, registering nothing, when no text changes.
- (BOOL)replaceMissingFontFamilies:(NSDictionary *)replacements;
@end

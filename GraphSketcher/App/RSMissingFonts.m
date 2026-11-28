#import "RSMissingFonts.h"
#import "RSStylePresets.h"
#import <GraphSketcherModel/RSAxis.h>
#import <GraphSketcherModel/RSGraph.h>
#import <GraphSketcherModel/RSGroup.h>
#import <GraphSketcherModel/RSText.h>
#import <GraphSketcherModel/RSTextLabel.h>
#import <GraphSketcherModel/RSUndoer.h>
#import <OmniAppKit/OAFontDescriptor.h>

// Sent up the responder chain by the bar's buttons; GraphWindowController implements them.
@protocol RSMissingFontsActions
- (IBAction)replaceMissingFonts:(id)sender;
- (IBAction)dismissMissingFontsBar:(id)sender;
@end

static NSArray *SortedNames(id names)
{
    return [[[NSSet setWithArray:[names isKindOfClass:NSArray.class] ? names : [names allObjects]] allObjects] sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

NSString *RSMissingFontsMessage(NSDictionary *missingFamilies)
{
    NSArray *families = SortedNames(missingFamilies.allKeys), *shown = SortedNames(missingFamilies.allValues);
    if (!families.count) return @"";
    NSString *list = [families componentsJoinedByString:@", "];
    NSString *substitutes = [NSListFormatter localizedStringByJoiningStrings:shown];
    if (families.count == 1)
        return [NSString stringWithFormat:NSLocalizedString(@"This document uses a font that isn’t installed: %@. It’s shown in %@.", @"Missing fonts bar, one family"), list, substitutes];
    return [NSString stringWithFormat:NSLocalizedString(@"This document uses fonts that aren’t installed: %@. They’re shown in %@.", @"Missing fonts bar, several families"), list, substitutes];
}

static NSString *MissingFamilyOfLabel(RSTextLabel *label)
{
    __block NSString *family = nil;
    NSAttributedString *text = label.attributedString;
    [text enumerateAttributesInRange:NSMakeRange(0, text.length) options:0 usingBlock:^(NSDictionary *attributes, NSRange range, BOOL *stop) {
        if ((family = RSMissingFontFamily(attributes))) *stop = YES;
    }];
    return family;
}

NSString *RSMissingFontFamilyOfElement(RSGraphElement *element)
{
    if ([element isKindOfClass:RSTextLabel.class]) return MissingFamilyOfLabel((RSTextLabel *)element);
    if ([element isKindOfClass:RSAxis.class]) {
        RSAxis *axis = (RSAxis *)element;
        NSMutableArray *labels = [NSMutableArray arrayWithObjects:axis.maxLabel, axis.minLabel, nil];
        [labels addObjectsFromArray:axis.userLabelsDictionary.allValues];
        for (RSTextLabel *label in labels) {
            NSString *family = MissingFamilyOfLabel(label);
            if (family) return family;
        }
        return nil;
    }
    if ([element isKindOfClass:RSGroup.class]) {
        for (RSGraphElement *member in [(RSGroup *)element elements]) {
            NSString *family = RSMissingFontFamilyOfElement([member isKindOfClass:RSTextLabel.class] || [member isKindOfClass:RSAxis.class] ? member : member.label);
            if (family) return family;
        }
    }
    return nil;
}

NSArray *RSInstalledFontFamilies(void)
{
    NSMutableArray *families = [NSMutableArray array];
    for (NSString *family in NSFontManager.sharedFontManager.availableFontFamilies)
        if (![family hasPrefix:@"."]) [families addObject:family];
    return SortedNames(families);
}

#pragma mark - Bar

static const CGFloat BarMargin = 12, BarGap = 8, IconSize = 16;
const CGFloat RSMissingFontsBarTintAlpha = 0.2;

// A system-yellow wash over the header material, so the bar reads as a warning and stands apart
// from the window around it. Drawn in -drawRect:, so the dynamic color follows light and dark.
@interface RSMissingFontsBarTint : NSView
@end
@implementation RSMissingFontsBarTint
- (void)drawRect:(NSRect)dirtyRect
{
    [[NSColor.systemYellowColor colorWithAlphaComponent:RSMissingFontsBarTintAlpha] set];
    NSRectFillUsingOperation(dirtyRect, NSCompositingOperationSourceOver);
}
- (NSView *)hitTest:(NSPoint)point { return nil; }
@end

@implementation RSMissingFontsBar
{
    NSVisualEffectView *_background;
    RSMissingFontsBarTint *_tint;
    NSImageView *_icon;
    NSBox *_separator;
}
@synthesize missingFamilies = _missingFamilies, messageField = _messageField, replaceButton = _replaceButton, dismissButton = _dismissButton;

- (instancetype)initWithFrame:(NSRect)frame
{
    if (!(self = [super initWithFrame:frame])) return nil;
    _background = [[NSVisualEffectView alloc] initWithFrame:self.bounds];
    _background.material = NSVisualEffectMaterialHeaderView;
    _background.blendingMode = NSVisualEffectBlendingModeWithinWindow;
    _background.state = NSVisualEffectStateFollowsWindowActiveState;
    _background.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [self addSubview:_background];
    _tint = [[RSMissingFontsBarTint alloc] initWithFrame:self.bounds];
    _tint.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _tint.accessibilityElement = NO;
    [self addSubview:_tint];

    NSImage *symbol = [NSImage imageWithSystemSymbolName:@"exclamationmark.triangle.fill" accessibilityDescription:nil];
    _icon = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, IconSize, IconSize)];
    _icon.image = [symbol imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[NSColor.systemYellowColor]]] ?: symbol;
    _icon.accessibilityElement = NO;  // decorative: the message says it
    _icon.cell.accessibilityElement = NO;
    [self addSubview:_icon];

    _messageField = [[NSTextField wrappingLabelWithString:@""] retain];
    _messageField.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    _messageField.textColor = NSColor.labelColor;
    _messageField.selectable = NO;
    [self addSubview:_messageField];

    _replaceButton = [[NSButton buttonWithTitle:NSLocalizedString(@"Replace Fonts…", @"Missing fonts bar button") target:nil action:@selector(replaceMissingFonts:)] retain];
    _dismissButton = [[NSButton buttonWithTitle:NSLocalizedString(@"Dismiss", @"Missing fonts bar button") target:nil action:@selector(dismissMissingFontsBar:)] retain];
    for (NSButton *button in @[_replaceButton, _dismissButton]) {
        button.controlSize = NSControlSizeSmall;
        button.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
        [button sizeToFit];
        [self addSubview:button];
    }
    _replaceButton.toolTip = NSLocalizedString(@"Choose an installed font for each font that isn’t installed.", @"Missing fonts bar button tooltip");
    _dismissButton.toolTip = NSLocalizedString(@"Hide this message. The document keeps its fonts.", @"Missing fonts bar button tooltip");

    _separator = [[NSBox alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(frame), 1)];
    _separator.boxType = NSBoxSeparator;
    _separator.autoresizingMask = NSViewWidthSizable | NSViewMaxYMargin;
    [self addSubview:_separator];

    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilityGroupRole;
    self.accessibilityLabel = NSLocalizedString(@"Missing fonts", @"Missing fonts bar accessibility label");
    return self;
}

- (void)dealloc
{
    [_missingFamilies release]; [_background release]; [_tint release]; [_icon release]; [_messageField release];
    [_replaceButton release]; [_dismissButton release]; [_separator release];
    [super dealloc];
}

- (void)setMissingFamilies:(NSDictionary *)missingFamilies
{
    if (_missingFamilies == missingFamilies) return;
    [_missingFamilies release];
    _missingFamilies = [missingFamilies copy];
    _messageField.stringValue = RSMissingFontsMessage(_missingFamilies);
    self.accessibilityHelp = _messageField.stringValue;
    self.needsLayout = YES;
}

- (CGFloat)messageWidthForWidth:(CGFloat)width
{
    return MAX(80, width - BarMargin - IconSize - BarGap - BarGap - NSWidth(_replaceButton.frame) - BarGap - NSWidth(_dismissButton.frame) - BarMargin);
}

- (CGFloat)heightForWidth:(CGFloat)width
{
    NSSize text = [_messageField.cell cellSizeForBounds:NSMakeRect(0, 0, [self messageWidthForWidth:width], CGFLOAT_MAX)];
    return ceil(MAX(MAX(text.height, NSHeight(_replaceButton.frame)) + 2 * BarGap, 34));
}

- (void)layout
{
    [super layout];
    NSRect bounds = self.bounds;
    CGFloat midY = NSMidY(bounds) + 0.5;  // above the 1 pt separator
    CGFloat x = NSMaxX(bounds) - BarMargin;
    for (NSButton *button in @[_dismissButton, _replaceButton]) {
        NSRect frame = button.frame;
        x -= NSWidth(frame);
        button.frame = NSMakeRect(x, round(midY - NSHeight(frame) / 2), NSWidth(frame), NSHeight(frame));
        x -= BarGap;
    }
    _icon.frame = NSMakeRect(BarMargin, round(midY - IconSize / 2), IconSize, IconSize);
    CGFloat width = [self messageWidthForWidth:NSWidth(bounds)];
    CGFloat height = [_messageField.cell cellSizeForBounds:NSMakeRect(0, 0, width, CGFLOAT_MAX)].height;
    _messageField.preferredMaxLayoutWidth = width;
    _messageField.frame = NSMakeRect(NSMaxX(_icon.frame) + BarGap, round(midY - height / 2), width, ceil(height));
    _separator.frame = NSMakeRect(0, 0, NSWidth(bounds), 1);
}

@end

#pragma mark - Replace Fonts sheet

@implementation RSReplaceFontsSheet
{
    NSDictionary *_missingFamilies;
    NSMutableDictionary *_popUpButtons;
    NSView *_content;
    NSButton *_replaceButton;
    NSWindow *_window;
    void (^_handler)(NSDictionary *);
}
@synthesize popUpButtons = _popUpButtons;

- (instancetype)initWithMissingFamilies:(NSDictionary *)missingFamilies
{
    if (!(self = [super init])) return nil;
    _missingFamilies = [missingFamilies copy];
    _popUpButtons = [[NSMutableDictionary alloc] init];

    NSTextField *title = [NSTextField labelWithString:NSLocalizedString(@"Replace Fonts", @"Replace Fonts sheet title")];
    title.font = [NSFont boldSystemFontOfSize:NSFont.systemFontSize];
    NSTextField *explanation = [NSTextField wrappingLabelWithString:NSLocalizedString(@"Choose an installed font for each font that isn’t installed. Text keeps its size, and its weight and italic where the new font has them.", @"Replace Fonts sheet explanation")];
    explanation.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    explanation.textColor = NSColor.secondaryLabelColor;
    explanation.preferredMaxLayoutWidth = 380;

    NSArray *installed = RSInstalledFontFamilies();
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *family in SortedNames(_missingFamilies.allKeys)) {
        NSTextField *name = [NSTextField labelWithString:[NSString stringWithFormat:NSLocalizedString(@"%@:", @"Replace Fonts sheet row label"), family]];
        name.alignment = NSTextAlignmentRight;
        NSPopUpButton *popUp = [[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO] autorelease];
        [popUp addItemsWithTitles:installed];
        NSString *shown = _missingFamilies[family];
        if ([popUp itemWithTitle:shown]) [popUp selectItemWithTitle:shown];
        popUp.accessibilityLabel = [NSString stringWithFormat:NSLocalizedString(@"Replacement for %@", @"Replace Fonts sheet pop-up accessibility label"), family];
        [popUp.widthAnchor constraintGreaterThanOrEqualToConstant:200].active = YES;
        _popUpButtons[family] = popUp;
        [rows addObject:@[name, popUp]];
    }
    // Standard sheet layout: 20 pt margins all round; the labels right-aligned on one edge and the
    // pop-ups on one leading edge (a grid); Cancel then Replace (the default) at the bottom right.
    NSGridView *grid = [NSGridView gridViewWithViews:rows];
    grid.rowSpacing = 8; grid.columnSpacing = 8;
    [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    [grid columnAtIndex:1].xPlacement = NSGridCellPlacementFill;
    grid.rowAlignment = NSGridRowAlignmentFirstBaseline;

    NSButton *cancel = [NSButton buttonWithTitle:NSLocalizedString(@"Cancel", @"Replace Fonts sheet button") target:self action:@selector(cancel:)];
    cancel.keyEquivalent = @"\033";
    NSButton *replace = [NSButton buttonWithTitle:NSLocalizedString(@"Replace", @"Replace Fonts sheet button") target:self action:@selector(replace:)];
    replace.keyEquivalent = @"\r";
    _replaceButton = [replace retain];

    const CGFloat margin = 20;
    CGFloat width = MAX(420, ceil(grid.fittingSize.width) + 2 * margin);
    explanation.preferredMaxLayoutWidth = width - 2 * margin;
    NSView *content = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, 200)] autorelease];
    for (NSView *view in @[title, explanation, grid, cancel, replace]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        [content addSubview:view];
    }
    [NSLayoutConstraint activateConstraints:@[
        [content.widthAnchor constraintEqualToConstant:width],
        [title.topAnchor constraintEqualToAnchor:content.topAnchor constant:margin],
        [title.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:margin],
        [title.trailingAnchor constraintLessThanOrEqualToAnchor:content.trailingAnchor constant:-margin],
        [explanation.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:6],
        [explanation.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:margin],
        [explanation.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-margin],
        [grid.topAnchor constraintEqualToAnchor:explanation.bottomAnchor constant:12],
        [grid.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:margin],
        [grid.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-margin],
        [replace.topAnchor constraintEqualToAnchor:grid.bottomAnchor constant:margin],
        [replace.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-margin],
        [replace.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-margin],
        [cancel.trailingAnchor constraintEqualToAnchor:replace.leadingAnchor constant:-12],
        [cancel.firstBaselineAnchor constraintEqualToAnchor:replace.firstBaselineAnchor],
        [cancel.leadingAnchor constraintGreaterThanOrEqualToAnchor:content.leadingAnchor constant:margin],
        [cancel.widthAnchor constraintGreaterThanOrEqualToConstant:80],
        [replace.widthAnchor constraintGreaterThanOrEqualToAnchor:cancel.widthAnchor],
    ]];
    _content = [content retain];
    return self;
}

// Made when first asked for, so the rows can be built and read without creating a window.
- (NSWindow *)window
{
    if (_window) return _window;
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 420, 200) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
    _window.releasedWhenClosed = NO;
    _window.title = NSLocalizedString(@"Replace Fonts", @"Replace Fonts sheet title");
    _window.contentView = _content;
    [_window setContentSize:_content.fittingSize];
    _window.initialFirstResponder = [_popUpButtons objectForKey:SortedNames(_missingFamilies.allKeys).firstObject];
    _window.defaultButtonCell = _replaceButton.cell;
    return _window;
}

- (void)dealloc
{
    [_missingFamilies release]; [_popUpButtons release]; [_content release]; [_replaceButton release]; [_window release]; [_handler release];
    [super dealloc];
}

- (NSDictionary *)replacements
{
    NSMutableDictionary *replacements = [NSMutableDictionary dictionary];
    [_popUpButtons enumerateKeysAndObjectsUsingBlock:^(NSString *family, NSPopUpButton *popUp, BOOL *stop) {
        if (popUp.titleOfSelectedItem.length) replacements[family] = popUp.titleOfSelectedItem;
    }];
    return replacements;
}

- (void)beginSheetModalForWindow:(NSWindow *)window completionHandler:(void (^)(NSDictionary *replacements))handler
{
    [_handler release];
    _handler = [handler copy];
    [self retain];  // until the sheet ends
    [window beginSheet:self.window completionHandler:^(NSModalResponse response) {
        void (^done)(NSDictionary *) = [[_handler retain] autorelease];
        [_handler release]; _handler = nil;
        if (done) done(response == NSModalResponseOK ? self.replacements : nil);
        [self autorelease];
    }];
}

- (void)endWithResponse:(NSModalResponse)response
{
    if (_window.sheetParent) [_window.sheetParent endSheet:_window returnCode:response];
    else if (_handler) {
        void (^done)(NSDictionary *) = [[_handler retain] autorelease];
        [_handler release]; _handler = nil;
        done(response == NSModalResponseOK ? self.replacements : nil);
    }
}
- (IBAction)replace:(id)sender { [self endWithResponse:NSModalResponseOK]; }
- (IBAction)cancel:(id)sender { [self endWithResponse:NSModalResponseCancel]; }

@end

#pragma mark - Replace Fonts

@implementation RSGraphEditor (RSMissingFonts)

- (BOOL)replaceMissingFontFamilies:(NSDictionary *)replacements
{
    if (!replacements.count) return NO;
    NSMutableArray *edits = [NSMutableArray array];
    for (RSTextLabel *label in [self.graph allTextLabels]) {
        NSAttributedString *original = label.attributedString;
        NSMutableAttributedString *text = [[original mutableCopy] autorelease];
        __block BOOL changed = NO;
        [original enumerateAttributesInRange:NSMakeRange(0, original.length) options:0 usingBlock:^(NSDictionary *attributes, NSRange range, BOOL *stop) {
            NSString *target = replacements[RSMissingFontFamily(attributes) ?: @""];
            if (!target) return;
            NSFont *shown = attributes[NSFontAttributeName];
            OAFontDescriptor *requested = RSRequestedFontDescriptor(attributes);
            OAFontDescriptor *inFamily = [requested newFontDescriptorWithFamily:target];
            OAFontDescriptor *sized = [inFamily newFontDescriptorWithSize:shown.pointSize];
            NSFont *font = [sized font];
            [sized release]; [inFamily release];
            if (![font.familyName isEqualToString:target])
                font = [NSFontManager.sharedFontManager convertFont:shown toFamily:target];
            if (![font.familyName isEqualToString:target]) return;  // not an installed family
            [text addAttribute:NSFontAttributeName value:font range:range];
            [text removeAttribute:OSRequestedFontAttributeName range:range];
            changed = YES;
        }];
        if (changed) [edits addObject:@[label, @"attributedString", text]];
    }
    if (!edits.count) return NO;
    [self.undoer endRepetitiveUndo];
    NSUndoManager *undo = self.graph.undoManager;
    [undo beginUndoGrouping];
    [self restoreStyleProperties:edits];
    [undo setActionName:NSLocalizedString(@"Replace Fonts", @"Undo action name")];
    [undo endUndoGrouping];
    [self.undoer endRepetitiveUndo];
    return YES;
}

@end

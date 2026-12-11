#import "RSStylePresets.h"
#import <CoreText/CoreText.h>
#import <GraphSketcherModel/RSGrid.h>
#import <GraphSketcherModel/RSUnknown.h>
#import <GraphSketcherModel/RSFill.h>
#import <GraphSketcherModel/RSConnectLine.h>
#import <GraphSketcherModel/RSGraphRenderer.h>
#import <GraphSketcherModel/RSTextLabel.h>
#import <GraphSketcherModel/RSUndoer.h>

void RSSetLocalCreationValue(RSGraph *graph, NSString *key, id value)
{
    if (!key || !value) return;
    NSMutableDictionary *defaults=[[graph.creationDefaults mutableCopy] autorelease]?:[NSMutableDictionary dictionary];
    defaults[key]=value; graph.creationDefaults=defaults;
}
void RSSetSeriesCreationValue(RSGraph *graph, RSUndoer *undoer, NSString *key, id value)
{
    if (!key || !value) return;
    // Asking for the series must not end the object's own repetitive undo (color panel, slider).
    id object=undoer.undoObject; NSString *action=[[undoer.undoAction retain] autorelease];
    BOOL first=[undoer firstUndoWithObject:graph key:[@"creationDefaults." stringByAppendingString:key]];
    undoer.undoObject=object; undoer.undoAction=action;
    if (first) { RSSetLocalCreationValue(graph,key,value); return; }
    NSUndoManager *manager=graph.undoManager; [manager disableUndoRegistration];
    @try { RSSetLocalCreationValue(graph,key,value); } @finally { [manager enableUndoRegistration]; }
}
NSString *RSCreationColorKey(RSGraphElement *element, BOOL fillMode, BOOL textMode)
{
    if ([element isKindOfClass:RSTextLabel.class]) return @"text-color";
    if ([element isKindOfClass:RSFill.class]) return @"fill-color";
    if ([element isKindOfClass:RSUnknown.class] || !element) return fillMode?@"fill-color":textMode?@"text-color":@"line-color";
    return @"line-color";
}

NSArray *RSStylePresetNames(void) { return @[@"Paper", @"Sketch", @"Chalkboard", @"Studio", @"Editorial"]; }

BOOL RSRegisterStyleFonts(NSBundle *bundle, NSError **error)
{
    for (NSString *name in @[@"Kalam-Regular", @"Kalam-Bold"]) {
        NSURL *url = [bundle URLForResource:name withExtension:@"ttf" subdirectory:@"StyleFonts"];
        if (!url) {
            if (error) *error = [NSError errorWithDomain:@"GraphinkStyleFonts" code:1 userInfo:@{NSLocalizedDescriptionKey:[NSString stringWithFormat:@"Missing bundled font %@", name]}];
            return NO;
        }
        CFErrorRef failure = NULL;
        BOOL result = CTFontManagerRegisterFontsForURL((CFURLRef)url, kCTFontManagerScopeProcess, &failure);
        if (!result && failure && CFErrorGetCode(failure) == kCTFontManagerErrorAlreadyRegistered) result = YES;
        if (!result && error) *error = [[(NSError *)failure retain] autorelease];
        if (failure) CFRelease(failure);
        if (!result) return NO;
    }
    return YES;
}

static NSColor *Ink(unsigned rgb)
{
    return [NSColor colorWithSRGBRed:((rgb >> 16) & 255)/255.0 green:((rgb >> 8) & 255)/255.0 blue:(rgb & 255)/255.0 alpha:1];
}
static CGFloat Linear(CGFloat v) { return v <= 0.04045 ? v/12.92 : pow((v + 0.055)/1.055, 2.4); }
static CGFloat Luminance(NSColor *c) { return 0.2126*Linear(c.redComponent) + 0.7152*Linear(c.greenComponent) + 0.0722*Linear(c.blueComponent); }
static CGFloat Contrast(NSColor *a, NSColor *b)
{
    CGFloat x = Luminance(a), y = Luminance(b);
    return (MAX(x,y)+0.05)/(MIN(x,y)+0.05);
}
static BOOL SameColor(NSColor *a, NSColor *b)
{
    if ([a isEqual:b]) return YES;
    NSColor *x=[a colorUsingColorSpace:NSColorSpace.sRGBColorSpace], *y=[b colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    return x && y && fabs(x.redComponent-y.redComponent)<0.00001 && fabs(x.greenComponent-y.greenComponent)<0.00001 && fabs(x.blueComponent-y.blueComponent)<0.00001 && fabs(x.alphaComponent-y.alphaComponent)<0.00001;
}
static BOOL SameCreationColor(NSColor *a,NSColor *b)
{
    return a==b || (a && b && RSCreationDefaultsEqual(@{@"color":a},@{@"color":b}));
}
void RSRememberTextFormatting(RSGraph *graph, NSAttributedString *before, NSAttributedString *after)
{
    if (!graph.creationDefaults || ![before.string isEqual:after.string]) return;
    for (NSUInteger i=0;i<after.length;i++) {
        NSFont *old=[before attribute:NSFontAttributeName atIndex:i effectiveRange:NULL],*font=[after attribute:NSFontAttributeName atIndex:i effectiveRange:NULL];
        if (font && ![font.fontName isEqual:old.fontName]) { RSSetLocalCreationValue(graph,@"font-name",font.fontName); break; }
    }
    for (NSUInteger i=0;i<after.length;i++) {
        NSColor *old=[before attribute:NSForegroundColorAttributeName atIndex:i effectiveRange:NULL],*color=[after attribute:NSForegroundColorAttributeName atIndex:i effectiveRange:NULL];
        if (color && !SameCreationColor(old,color)) { RSSetLocalCreationValue(graph,@"text-color",color); break; }
    }
}
static BOOL Neutral(NSColor *color)
{
    NSColor *rgb=[color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    return rgb && MAX(rgb.redComponent,MAX(rgb.greenComponent,rgb.blueComponent))-MIN(rgb.redComponent,MIN(rgb.greenComponent,rgb.blueComponent))<0.12;
}
static NSColor *Composite(NSColor *c, NSColor *background)
{
    CGFloat alpha=c.alphaComponent;
    return [NSColor colorWithSRGBRed:c.redComponent*alpha+background.redComponent*(1-alpha)
                             green:c.greenComponent*alpha+background.greenComponent*(1-alpha)
                              blue:c.blueComponent*alpha+background.blueComponent*(1-alpha) alpha:1];
}
// Opacity is intentional: very translucent fills cannot promise stroke-level contrast.
static NSColor *Legible(NSColor *original, NSColor *background, NSColor *ink, CGFloat target)
{
    NSColor *rgb=[original colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    if (!rgb || rgb.alphaComponent==0 || Contrast(Composite(rgb,background),background)>=target-0.001) return original;
    NSColor *limit=[[rgb blendedColorWithFraction:0.85 ofColor:ink] colorWithAlphaComponent:rgb.alphaComponent];
    if (Contrast(Composite(limit,background),background)<target) return original;
    CGFloat low=0,high=0.85; // Retain at least 15% of each source hue, even if opacity limits contrast.
    for (NSUInteger i=0;i<20;i++) {
        CGFloat middle=(low+high)/2;
        NSColor *candidate=[[rgb blendedColorWithFraction:middle ofColor:ink] colorWithAlphaComponent:rgb.alphaComponent];
        if (Contrast(Composite(candidate,background),background)<target) low=middle; else high=middle;
    }
    return [[rgb blendedColorWithFraction:high ofColor:ink] colorWithAlphaComponent:rgb.alphaComponent];
}
// Each preset's data palette, slot by slot: blue, teal, orange, purple, red, green. Paper's is the
// palette of the bundled examples and of `graphink create`. A data color that is one of these slots
// in any preset (within rounding: the examples store two decimals) takes the same slot of the preset
// being applied, so presets can be applied in any order and back. Every slot keeps at least 4.5:1
// against its own background, enough for text, so a slot is used as it is, never adjusted for
// contrast, and stays recognizable. Other colors are the user's own and keep their hue.
enum { RSPaletteSlots = 6 };
static const unsigned Palettes[][RSPaletteSlots] = {
    {0x1F61A8, 0x087863, 0xB84F14, 0x7D4A9E, 0xB3261E, 0x2E7D32},  // Paper: the example palette
    {0x2D5A8A, 0x2F6E5F, 0xA9542B, 0x6B4A86, 0xA23A2E, 0x4F7334},  // Sketch: muted pen inks
    {0xB9D7F2, 0x9FDCC8, 0xF5CF8A, 0xD6C1EC, 0xF4A9A0, 0xC6E3A0},  // Chalkboard: pale chalks
    {0x2160D9, 0x007A75, 0xC4480A, 0x7442CC, 0xD11F3A, 0x1A7D45},  // Studio: bright, saturated
    {0x1D5FA8, 0x1E7A80, 0xC2410C, 0x6A4C9C, 0xC8102E, 0x377A3C},  // Editorial: news-chart colors
};
static const unsigned PresetBackgrounds[] = {0xFFFFFF, 0xFBF5E9, 0x263330, 0xF8FAFD, 0xFAFAF8};
static const unsigned PresetInks[] = {0x30343B, 0x443D35, 0xF3EEDC, 0x24374D, 0x1A1D21};
// The palette slot of a data color (an sRGB color), or NSNotFound.
static NSUInteger PaletteSlot(NSColor *rgb)
{
    for (NSUInteger preset = 0; preset < sizeof(Palettes)/sizeof(Palettes[0]); preset++)
        for (NSUInteger slot = 0; slot < RSPaletteSlots; slot++) {
            unsigned hex = Palettes[preset][slot];
            if (fabs(rgb.redComponent - ((hex >> 16) & 255)/255.0) < 0.025 && fabs(rgb.greenComponent - ((hex >> 8) & 255)/255.0) < 0.025
                && fabs(rgb.blueComponent - (hex & 255)/255.0) < 0.025) return slot;
        }
    return NSNotFound;
}
// The color a preset gives a line, point, fill or colored text, at the given opacity: its palette's
// slot for a palette color, the preset ink for a grey that would be lost on the new background,
// otherwise the color itself made legible.
static NSColor *PresetDataColor(NSColor *color, CGFloat alpha, NSUInteger index, NSColor *background, NSColor *ink, CGFloat target)
{
    NSColor *rgb = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    if (!rgb || rgb.alphaComponent == 0) return color;
    NSUInteger slot = PaletteSlot(rgb);
    if (slot != NSNotFound) return [Ink(Palettes[index][slot]) colorWithAlphaComponent:alpha];
    rgb = [rgb colorWithAlphaComponent:alpha];
    if (Neutral(rgb))
        return Contrast(Composite(rgb, background), background) >= target - 0.001 ? rgb : [ink colorWithAlphaComponent:alpha];
    return Legible(rgb, background, ink, target);
}
NSColor *RSStyleCreationColor(NSColor *color, RSGraph *graph, BOOL fill)
{
    NSColor *background=[graph.backgroundColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    if (!background) return color;
    NSColor *ink=Contrast(Ink(0),background)>Contrast(Ink(0xFFFFFF),background)?Ink(0):Ink(0xFFFFFF);
    // Preserve personalized inks on light canvases; only repair default creation on dark canvases.
    return Luminance(background)<0.18 ? Legible(color,background,ink,fill?1.5:3) : color;
}
void RSAdaptNewObjectColor(RSGraphElement *element, BOOL fill)
{
    RSGraph *graph=element.graph;
    BOOL text=[element isKindOfClass:RSTextLabel.class];
    NSColor *color=graph.creationDefaults[text?@"text-color":fill?@"fill-color":@"line-color"];
    if (!color) color=RSStyleCreationColor(element.color,graph,fill);
    NSString *fontName=text?graph.creationDefaults[@"font-name"]:nil;
    NSUndoManager *undo=element.graph.undoManager;
    [undo disableUndoRegistration];
    @try {
        if (!SameCreationColor(color,element.color)) element.color=color;
        if (fontName) {
            RSTextLabel *label=(RSTextLabel *)element;
            NSMutableAttributedString *value=[[[label attributedString] mutableCopy] autorelease];
            [label.attributedString enumerateAttribute:NSFontAttributeName inRange:NSMakeRange(0,value.length) options:0 usingBlock:^(NSFont *font,NSRange range,BOOL *stop) {
                NSFont *target=[NSFont fontWithName:fontName size:font?font.pointSize:13];
                if (!target) return;
                NSFontManager *manager=[NSFontManager sharedFontManager];
                NSFontTraitMask traits=(font ? [manager traitsOfFont:font] : 0)|[manager traitsOfFont:target];
                NSFont *converted=[manager convertFont:target toHaveTrait:traits];
                if ([manager traitsOfFont:converted]!=traits) converted=font;
                if (converted) [value addAttribute:NSFontAttributeName value:converted range:range];
            }];
            label.attributedString=value;
        }
    } @finally { [undo enableUndoRegistration]; }
}
void RSAcceptStyleCreationDefaults(RSGraphElement *element, BOOL fill)
{
    // Tool preview/default refresh must not create edits for an uncommitted object.
    NSUndoManager *undo=element.graph.undoManager;
    [undo disableUndoRegistration];
    @try {
        [(id)element acceptLatestDefaults];
        RSAdaptNewObjectColor(element,fill);
    } @finally { [undo enableUndoRegistration]; }
}
void RSPositionNewLabel(RSGraphRenderer *renderer, RSGraphElement *owner)
{
    BOOL creating=owner.label==nil;
    [renderer positionLabel:nil forOwner:owner];
    if (creating) RSAdaptNewObjectColor(owner.label, NO);
}
static void Edit(NSMutableArray *edits, id object, NSString *key, id value)
{
    id current=[object valueForKey:key];
    if ([key isEqual:@"creationDefaults"] && RSCreationDefaultsEqual(current,value)) return;
    if ([current isKindOfClass:NSColor.class] && [value isKindOfClass:NSColor.class] && SameColor(current,value)) return;
    // A width read back from a document can differ from the computed one in its last bits.
    if ([current isKindOfClass:NSNumber.class] && [value isKindOfClass:NSNumber.class] && fabs([current doubleValue]-[value doubleValue])<0.0005) return;
    if (![current isEqual:value]) [edits addObject:@[object, key, value?:NSNull.null]];
}

// Sketch and Chalkboard use Kalam Regular and Bold (Kalam has no italic); Paper, Studio and Editorial
// Helvetica Neue and its Medium, the catalog's bold. The model does not tell a title from a note, so
// free text keeps only whether it was emphasized.
NSFont *RSStyleFont(NSUInteger index, RSGraph *graph, RSTextLabel *label, NSFont *font)
{
    NSFontManager *manager = [NSFontManager sharedFontManager];
    BOOL tick = label.isAxisTickLabel || [graph isAxisEndLabel:label];
    BOOL emphasis = !tick && ([graph isAxisTitle:label] || label.owner || (font && ([manager weightOfFont:font] >= 6 || ([manager traitsOfFont:font] & NSBoldFontMask))));
    BOOL italic = font && ([manager traitsOfFont:font] & NSItalicFontMask);
    NSString *name;
    if ((index == 1 || index == 2) && !tick) name = emphasis ? @"Kalam-Bold" : @"Kalam-Regular";
    else name = emphasis ? (italic ? @"HelveticaNeue-MediumItalic" : @"HelveticaNeue-Medium") : (italic ? @"HelveticaNeue-Italic" : @"HelveticaNeue");
    return [NSFont fontWithName:name size:font ? font.pointSize : 13] ?: font;
}

@implementation RSGraphEditor (RSStylePresets)

- (void)restoreStyleProperties:(NSArray *)edits
{
    NSUndoManager *undo = self.graph.undoManager;
    NSMutableArray *inverse = [NSMutableArray array];
    for (NSArray *edit in edits)
        [inverse addObject:@[edit[0], edit[1], [[[edit[0] valueForKey:edit[1]] copy] autorelease]?:NSNull.null]];
    [[undo prepareWithInvocationTarget:self] restoreStyleProperties:inverse];
    [undo disableUndoRegistration];
    @try {
        for (NSArray *edit in edits) [edit[0] setValue:edit[2]==NSNull.null?nil:edit[2] forKey:edit[1]];
    } @finally { [undo enableUndoRegistration]; }
    [self setNeedsDisplay];
}

- (BOOL)applyStylePreset:(NSUInteger)index
{
    if (index >= RSStylePresetNames().count) return NO;
    const unsigned *backgrounds = PresetBackgrounds, *inks = PresetInks;
    const unsigned grids[] = {0xD8DCE2, 0xDDD2BE, 0x56665F, 0xD8E1ED, 0xC9CED4};
    // Editorial draws new lines and fills in its accent blue and tick numbers in a softer grey.
    const unsigned accents[] = {0x30343B, 0x443D35, 0xF3EEDC, 0x24374D, 0x1D5FA8};
    const unsigned ticks[] = {0x30343B, 0x443D35, 0xF3EEDC, 0x24374D, 0x4B5159};
    // Line weight and fill strength, relative to Paper: Studio bold with strong washes, Editorial fine
    // rules (lighter washes would fall under the fills' contrast target and be darkened toward the ink),
    // Chalkboard and Sketch a little heavier, like chalk and pen. A wash k turns opacity a into
    // 1 - (1 - a)^k: about k times a for light fills, never past opaque, and exactly invertible. The
    // preset a graph has now is the one whose background it has (any other background counts as
    // Paper), so presets apply in any order and back.
    const CGFloat strokes[] = {1, 1.15, 1.3, 1.45, 0.75};
    const CGFloat washes[] = {1, 1, 1.25, 1.6, 1};
    const BOOL editorial = index == 4;
    NSColor *background = Ink(backgrounds[index]), *ink = Ink(inks[index]), *accent = Ink(accents[index]), *tickInk = Ink(ticks[index]);
    RSGraph *graph = self.graph;
    NSUInteger current = 0;
    for (NSUInteger preset = 0; preset < RSStylePresetNames().count; preset++)
        if (SameColor(graph.backgroundColor, Ink(backgrounds[preset]))) current = preset;
    NSMutableArray *edits = [NSMutableArray array];
    Edit(edits, graph, @"creationDefaults", @{@"font-name":(index==1 || index==2)?@"Kalam-Regular":@"HelveticaNeue",@"line-color":accent,@"fill-color":[accent colorWithAlphaComponent:editorial?0.3:0.25],@"text-color":ink});
    Edit(edits, graph, @"backgroundColor", background);
    for (RSAxis *axis in @[graph.xAxis, graph.yAxis]) {
        Edit(edits, axis, @"color", ink);
        Edit(edits, axis.grid, @"color", Ink(grids[index]));
    }
    if (editorial) {
        // Horizontal rules only (the x axis owns the lines drawn at y ticks): a baseline under the
        // data, no value-axis line or tick marks.
        Edit(edits, graph.xAxis, @"displayAxis", @YES);
        Edit(edits, graph.xAxis, @"displayGrid", @YES);
        Edit(edits, graph.yAxis, @"displayAxis", @NO);
        Edit(edits, graph.yAxis, @"displayTicks", @NO);
        Edit(edits, graph.yAxis, @"displayGrid", @NO);
    }
    NSMutableSet *labels = [NSMutableSet setWithArray:graph.allLabels];
    [labels addObjectsFromArray:@[graph.xAxis.title, graph.yAxis.title, graph.xAxis.minLabel, graph.xAxis.maxLabel, graph.yAxis.minLabel, graph.yAxis.maxLabel]];
    for (RSTextLabel *label in labels) {
        NSMutableAttributedString *text = [[[label attributedString] mutableCopy] autorelease];
        [label.attributedString enumerateAttribute:NSFontAttributeName inRange:NSMakeRange(0, text.length) options:0 usingBlock:^(NSFont *font, NSRange range, BOOL *stop) {
            NSFont *replacement = RSStyleFont(index, graph, label, font);
            if (replacement && ![replacement isEqual:font]) [text addAttribute:NSFontAttributeName value:replacement range:range];
        }];
        [label.attributedString enumerateAttribute:NSForegroundColorAttributeName inRange:NSMakeRange(0, text.length) options:0 usingBlock:^(NSColor *color, NSRange range, BOOL *stop) {
            BOOL neutral=Neutral(color);
            NSColor *replacement=[graph isAxisLabel:label] || neutral || !color ? [(label.isAxisTickLabel?tickInk:ink) colorWithAlphaComponent:color?color.alphaComponent:1] : PresetDataColor(color,color.alphaComponent,index,background,ink,4.5);
            // Finish neutral classification now so the mapped color is a fixed point.
            if (Neutral(replacement)) replacement=[(label.isAxisTickLabel?tickInk:ink) colorWithAlphaComponent:replacement.alphaComponent];
            if (!SameColor(color,replacement)) [text addAttribute:NSForegroundColorAttributeName value:replacement range:range];
        }];
        Edit(edits, label, @"attributedString", text);
    }
    for (RSGraphElement *line in graph.Lines)
        Edit(edits, line, @"width", @(round(line.width / strokes[current] * strokes[index] * 1000) / 1000));
    for (NSArray *elements in @[graph.Lines, graph.Vertices, graph.Fills])
        for (RSGraphElement *element in elements) {
            NSColor *color = element.color;
            CGFloat alpha = color.alphaComponent;
            if (elements == graph.Fills) alpha = round((1 - pow(1 - alpha, washes[index] / washes[current])) * 10000) / 10000;
            Edit(edits, element, @"color", PresetDataColor(color, alpha, index, background, ink, elements==graph.Fills?1.5:3));
        }
    if (!edits.count) return NO;
    [self.undoer endRepetitiveUndo];
    NSUndoManager *undo = graph.undoManager;
    [undo beginUndoGrouping];
    [self restoreStyleProperties:edits];
    [undo setActionName:[NSString stringWithFormat:NSLocalizedString(@"Apply %@ Style", @"Undo style preset"), RSStylePresetNames()[index]]];
    [undo endUndoGrouping];
    [self.undoer endRepetitiveUndo];
    return YES;
}
@end

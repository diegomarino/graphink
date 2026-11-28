// Documents whose text uses fonts that aren't installed (#23), on the production document, editor,
// window controller and Style inspector. Run by Checks/check-missing-fonts.py in two modes:
// - windowless: builds the fixture (Examples/Templates/bar-chart.graphink with its axis titles in two
//   families that cannot exist and a category label in the bundled Kalam), then reopen + save keeps
//   the names, a size change keeps them and an explicit font choice replaces them; the bar's text and
//   substitute; Replace Fonts changes every use in one undo step that undo restores; documents without
//   missing fonts (every example, a Sketch preset document in Kalam saved and reopened) report none;
//   Edit ▸ Font ▸ Replace Fonts… is validated by the window controller without loading its window.
// - windows: the same fixture in a nib-loaded document window that is never shown: the bar above
//   the canvas, its key view loop, accessibility and appearances; the inspector's missing state;
//   Replace, undo, redo and Dismiss; Edit ▸ Font ▸ Replace Fonts… after Dismiss begins the sheet; a document
//   without missing fonts has no bar.
// No application delegate, launch loop or visible window.
#import "GraphDocument.h"
#import "GraphWindowController.h"
#import "RSGraphView.h"
#import "RSInspectorSidebar.h"
#import "RSMissingFonts.h"
#import "RSStylePresets.h"
#import <GraphSketcherModel/RSAxis.h>
#import <GraphSketcherModel/RSGraph.h>
#import <GraphSketcherModel/RSGraphArchive.h>
#import <GraphSketcherModel/RSGraphEditor.h>
#import <GraphSketcherModel/RSText.h>
#import <GraphSketcherModel/RSTextLabel.h>
#import <GraphSketcherModel/RSUndoer.h>
#import <OmniAppKit/OAFontDescriptor.h>
#import <OmniInspector/OIInspectorTabController.h>
#import <OmniFoundation/OFController.h>
#import <OmniFoundation/OFPreference.h>
#import <objc/runtime.h>

static NSString * const MissingSans = @"Graphink Missing Sans", * const MissingSerif = @"Graphink Missing Serif";

@interface FixtureDocumentController : NSDocumentController
@end
@implementation FixtureDocumentController
- (id)makeUntitledDocumentOfType:(NSString *)typeName error:(NSError **)outError {
    return [[[GraphDocument alloc] initWithType:RSGraphFileType error:outError] autorelease];
}
@end
@interface GraphWindowController (MissingFontsChecks)
- (RSInspectorSidebar *)inspectorSidebar;
@end

static void Check(BOOL condition, NSString *message) {
    if (!condition) [NSException raise:@"MissingFontsCheckFailure" format:@"%@", message];
}
static void Drain(void) {
    for (int turn = 0; turn < 3; turn++) {
        __block BOOL finished = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; });
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
        while (!finished && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
        Check(finished, @"Main queue did not drain");
    }
}
static NSString *Directory, *Root;
static NSURL *FileURL(NSString *name) { return [NSURL fileURLWithPath:[Directory stringByAppendingPathComponent:name]]; }

// The font-family values of a document's graph XML, counted.
static NSCountedSet *Families(NSURL *url) {
    NSError *error = nil;
    NSDictionary *parts = [RSGraphArchive readURL:url error:&error];
    Check(parts[@"xml"] != nil, [NSString stringWithFormat:@"%@ reads: %@", url.lastPathComponent, error]);
    NSString *xml = [[[NSString alloc] initWithData:parts[@"xml"] encoding:NSUTF8StringEncoding] autorelease];
    NSRegularExpression *family = [NSRegularExpression regularExpressionWithPattern:@"<value key=\"font-family\">([^<]*)</value>" options:0 error:NULL];
    NSCountedSet *families = [NSCountedSet set];
    for (NSTextCheckingResult *match in [family matchesInString:xml options:0 range:NSMakeRange(0, xml.length)])
        [families addObject:[xml substringWithRange:[match rangeAtIndex:1]]];
    return families;
}
static NSString *Describe(NSCountedSet *set) {
    NSMutableArray *items = [NSMutableArray array];
    for (id item in [set.allObjects sortedArrayUsingSelector:@selector(compare:)]) [items addObject:[NSString stringWithFormat:@"%@ ×%lu", item, (unsigned long)[set countForObject:item]]];
    return [items componentsJoinedByString:@", "];
}

// The fixture: the bar chart template with the x-axis title in MissingSans, the y-axis title in
// MissingSerif and the first category label in Kalam, written by the production OPC writer.
static NSURL *MakeFixture(void) {
    NSURL *template = [NSURL fileURLWithPath:[Root stringByAppendingPathComponent:@"Examples/Templates/bar-chart.graphink"]];
    NSError *error = nil;
    NSDictionary *parts = [RSGraphArchive readURL:template error:&error];
    Check(parts != nil, [NSString stringWithFormat:@"Template reads: %@", error]);
    NSString *xml = [[[NSString alloc] initWithData:parts[@"xml"] encoding:NSUTF8StringEncoding] autorelease];
    NSString *helvetica = @"<value key=\"font-family\">Helvetica Neue</value>";
    NSArray *runs = [xml componentsSeparatedByString:helvetica];
    Check(runs.count > 4 && [runs[1] containsString:@"<lit>Category</lit>"] && [runs[2] containsString:@"<lit>Value</lit>"] && [runs[3] containsString:@"<lit>Category 1</lit>"], @"The template's first runs are the two axis titles and the first category");
    NSArray *families = @[MissingSans, MissingSerif, @"Kalam"];
    NSMutableString *fixture = [NSMutableString stringWithString:runs[0]];
    for (NSUInteger index = 1; index < runs.count; index++) {
        [fixture appendString:index <= families.count ? [NSString stringWithFormat:@"<value key=\"font-family\">%@</value>", families[index - 1]] : helvetica];
        [fixture appendString:runs[index]];
    }
    NSURL *url = FileURL(@"missing-fonts.graphink");
    Check([RSGraphArchive writeXML:[fixture dataUsingEncoding:NSUTF8StringEncoding] defaults:parts[@"defaults"] preview:parts[@"preview"] encoding:RSGraphArchiveOPC toURL:url error:&error], [NSString stringWithFormat:@"Fixture written: %@", error]);
    return url;
}

static GraphDocument *Open(NSURL *url) {
    NSError *error = nil;
    GraphDocument *document = [[[GraphDocument alloc] initWithContentsOfURL:url ofType:RSGraphFileType error:&error] autorelease];
    Check(document != nil, [NSString stringWithFormat:@"%@ opens: %@", url.lastPathComponent, error]);
    return document;
}
static void Save(GraphDocument *document, NSURL *url) {
    NSError *error = nil;
    Check([document writeToURL:url ofType:RSGraphFileType error:&error], [NSString stringWithFormat:@"%@ saves: %@", url.lastPathComponent, error]);
}
static void ClearHistory(GraphDocument *document) {
    [document.undoer endRepetitiveUndo];
    Drain();
    [document.undoManager removeAllActions];
    [document updateChangeCount:NSChangeCleared];
}
static RSTextLabel *Label(RSGraph *graph, NSString *text) {
    for (RSTextLabel *label in graph.allTextLabels)
        if ([label.text isEqualToString:text]) return label;
    Check(NO, [@"No label " stringByAppendingString:text]);
    return nil;
}
static NSFont *FontOf(RSTextLabel *label) { return [label.attributedString attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL]; }
static NSArray *Texts(RSGraph *graph) {
    NSMutableArray *texts = [NSMutableArray array];
    for (RSTextLabel *label in graph.allTextLabels) [texts addObject:[label.attributedString.copy autorelease]];
    return texts;
}

static NSString *Substitute;  // the family the missing fonts are shown in on this Mac
static RSReplaceFontsSheet *BegunSheet;  // the sheet Replace Fonts… began, and on which window
static NSWindow *BegunParent;

static void CheckWindowless(void) {
    NSURL *fixture = MakeFixture();
    NSCountedSet *written = Families(fixture);
    Check([written countForObject:MissingSans] == 1 && [written countForObject:MissingSerif] == 1 && [written countForObject:@"Kalam"] == 1, [@"Fixture families: " stringByAppendingString:Describe(written)]);
    for (NSString *family in @[MissingSans, MissingSerif])
        Check(![NSFontManager.sharedFontManager.availableFontFamilies containsObject:family], [family stringByAppendingString:@" must not be installed"]);
    puts("PASS fixture: two axis titles in families that cannot exist and a category label in the bundled Kalam");

    GraphDocument *document = Open(fixture);
    RSGraph *graph = document.editor.graph;
    NSDictionary *missing = graph.missingFontFamilies;
    Substitute = [[missing[MissingSans] copy] autorelease];
    Check(missing.count == 2 && Substitute.length && [missing[MissingSerif] isEqualToString:Substitute] && [NSFontManager.sharedFontManager.availableFontFamilies containsObject:Substitute], [NSString stringWithFormat:@"Exactly the two missing families, shown in one installed substitute: %@", missing]);
    Check([FontOf(Label(graph, @"Category 1")).familyName isEqualToString:@"Kalam"] && !missing[@"Kalam"], @"The bundled Kalam is drawn and never counts as missing");
    Check([FontOf(Label(graph, @"Category")).familyName isEqualToString:Substitute], @"The missing family is shown in its substitute");
    printf("PASS open: missing %s and %s, shown in %s; Kalam is not missing\n", MissingSans.UTF8String, MissingSerif.UTF8String, Substitute.UTF8String);

    // Reopen and save, twice: every font-family value is unchanged.
    Save(document, FileURL(@"resaved.graphink"));
    Check([Families(FileURL(@"resaved.graphink")) isEqual:written], [@"Saved families: " stringByAppendingString:Describe(Families(FileURL(@"resaved.graphink")))]);
    GraphDocument *reopened = Open(FileURL(@"resaved.graphink"));
    Check([reopened.editor.graph.missingFontFamilies isEqual:missing], @"The reopened document reports the same missing families");
    Save(reopened, FileURL(@"resaved-twice.graphink"));
    Check([Families(FileURL(@"resaved-twice.graphink")) isEqual:written], [@"Saved twice: " stringByAppendingString:Describe(Families(FileURL(@"resaved-twice.graphink")))]);
    puts("PASS reopen and save: the missing family names are written back unchanged, twice");

    // The control for check-missing-fonts.py: the fixture with the font each missing run is shown in
    // chosen explicitly, so its rendering must equal the fixture's (nothing is drawn for a missing font).
    GraphDocument *control = Open(fixture);
    for (NSString *text in @[@"Category", @"Value"]) {
        RSTextLabel *label = Label(control.editor.graph, text);
        label.fontDescriptor = [[[OAFontDescriptor alloc] initWithFont:FontOf(label)] autorelease];
    }
    Check(control.editor.graph.missingFontFamilies.count == 0, @"The control names only installed fonts");
    Save(control, FileURL(@"control.graphink"));

    // A new size keeps the family; an explicit font choice (the substitute itself) replaces it.
    RSTextLabel *title = Label(reopened.editor.graph, @"Category");
    title.fontSize = 21;
    Check(reopened.editor.graph.missingFontFamilies[MissingSans] != nil, @"A size change keeps the missing family");
    Save(reopened, FileURL(@"resized.graphink"));
    Check([Families(FileURL(@"resized.graphink")) countForObject:MissingSans] == 1, @"A resized label keeps its family when saved");
    // Replace Fonts on a resized run: the replacement, not the substitute, is saved.
    GraphDocument *resized = Open(FileURL(@"resized.graphink"));
    Label(resized.editor.graph, @"Category").fontSize = 22;
    ClearHistory(resized);
    Check([resized.editor replaceMissingFontFamilies:@{MissingSans: @"Helvetica Neue"}], @"Replace applies to a resized label"); Drain();
    Save(resized, FileURL(@"resized-replaced.graphink"));
    NSCountedSet *replacedFamilies = Families(FileURL(@"resized-replaced.graphink"));
    Check([replacedFamilies countForObject:MissingSans] == 0 && [replacedFamilies countForObject:Substitute] == 0, [NSString stringWithFormat:@"A resized label saves the family chosen in Replace Fonts: %@", replacedFamilies]);
    [resized close]; Drain();
    title.fontDescriptor = [[[OAFontDescriptor alloc] initWithFont:FontOf(title)] autorelease];
    Check(!reopened.editor.graph.missingFontFamilies[MissingSans] && reopened.editor.graph.missingFontFamilies[MissingSerif], @"Choosing a font for one label replaces only its family");
    Save(reopened, FileURL(@"chosen.graphink"));
    Check([Families(FileURL(@"chosen.graphink")) countForObject:MissingSans] == 0 && [Families(FileURL(@"chosen.graphink")) countForObject:Substitute] == 1, @"The chosen font is saved");
    puts("PASS edits: a new size keeps the missing family; choosing a font saves the chosen one");

    // The bar's message, from the document's own families and substitute.
    RSMissingFontsBar *bar = [[[RSMissingFontsBar alloc] initWithFrame:NSMakeRect(0, 0, 700, 40)] autorelease];
    bar.missingFamilies = missing;
    NSString *expected = [NSString stringWithFormat:@"This document uses fonts that aren’t installed: %@, %@. They’re shown in %@.", MissingSans, MissingSerif, Substitute];
    Check([bar.messageField.stringValue isEqualToString:expected], [NSString stringWithFormat:@"Bar text '%@', expected '%@'", bar.messageField.stringValue, expected]);
    Check([RSMissingFontsMessage(@{@"Foo": @"Helvetica"}) isEqualToString:@"This document uses a font that isn’t installed: Foo. It’s shown in Helvetica."], @"One family reads in the singular");
    Check([bar.replaceButton.title isEqualToString:@"Replace Fonts…"] && bar.replaceButton.action == @selector(replaceMissingFonts:) && bar.replaceButton.target == nil, @"Replace Fonts… goes up the responder chain");
    Check([bar.dismissButton.title isEqualToString:@"Dismiss"] && bar.dismissButton.action == @selector(dismissMissingFontsBar:) && bar.dismissButton.target == nil, @"Dismiss goes up the responder chain");
    Check([bar heightForWidth:700] >= 34 && [bar heightForWidth:320] > [bar heightForWidth:700], @"The bar grows when its message wraps");
    printf("PASS bar text: \"%s\"\n", expected.UTF8String);

    // Edit ▸ Font ▸ Replace Fonts…, validated by the production window controller with no window loaded:
    // enabled while the document has a missing family, also after the bar was dismissed; disabled
    // once nothing is missing and for a document whose fonts are installed.
    GraphDocument *menuDocument = Open(fixture);
    GraphWindowController *menuOwner = [[[GraphWindowController alloc] init] autorelease];
    NSMenuItem *menuItem = [[[NSMenuItem alloc] initWithTitle:@"Replace Fonts…" action:@selector(replaceMissingFonts:) keyEquivalent:@""] autorelease];
    Check(![menuOwner validateMenuItem:menuItem], @"Replace Fonts… is disabled without a document graph");
    [menuOwner setValue:menuDocument.editor.graph forKey:@"_graph"];
    Check([menuOwner validateMenuItem:menuItem], @"Replace Fonts… is enabled for a document with missing families");
    [menuOwner dismissMissingFontsBar:nil];
    Check([[menuOwner valueForKey:@"_missingFontsDismissed"] boolValue] && [menuOwner validateMenuItem:menuItem], @"Replace Fonts… stays enabled after Dismiss");
    ClearHistory(menuDocument);
    Check([menuDocument.editor replaceMissingFontFamilies:@{MissingSans: @"Helvetica Neue", MissingSerif: @"Helvetica Neue"}], @"Replace applies"); Drain();
    Check(![menuOwner validateMenuItem:menuItem], @"Replace Fonts… is disabled once no missing family is left");
    [menuDocument.undoManager undo]; Drain();
    Check([menuOwner validateMenuItem:menuItem], @"Undo enables Replace Fonts… again");
    GraphDocument *plainDocument = Open([NSURL fileURLWithPath:[Root stringByAppendingPathComponent:@"Examples/Templates/bar-chart.graphink"]]);
    [menuOwner setValue:plainDocument.editor.graph forKey:@"_graph"];
    Check(![menuOwner validateMenuItem:menuItem], @"Replace Fonts… is disabled for a document without missing fonts");
    [menuOwner setValue:nil forKey:@"_graph"];
    Check(!menuOwner.isWindowLoaded, @"Validating the menu item loads no window");
    puts("PASS menu validation: Edit > Font > Replace Fonts... is enabled with missing families, also after Dismiss, and disabled without them");

    // Replace Fonts…: the sheet offers installed families with the substitute selected, and Replace
    // changes every use in one undo step.
    document = Open(fixture);
    graph = document.editor.graph;
    ClearHistory(document);
    RSReplaceFontsSheet *sheet = [[[RSReplaceFontsSheet alloc] initWithMissingFamilies:graph.missingFontFamilies] autorelease];
    NSPopUpButton *sans = sheet.popUpButtons[MissingSans], *serif = sheet.popUpButtons[MissingSerif];
    Check(sheet.popUpButtons.count == 2 && [sans.titleOfSelectedItem isEqualToString:Substitute] && [serif.titleOfSelectedItem isEqualToString:Substitute], @"One pop-up per missing family, the substitute selected");
    Check([sans itemWithTitle:@"Kalam"] && [sans itemWithTitle:@"Helvetica Neue"] && ![sans itemWithTitle:MissingSans] && ![sans.itemTitles.firstObject hasPrefix:@"."], @"The pop-ups list installed families, the bundled Kalam included");
    Check([sans.accessibilityLabel isEqualToString:[@"Replacement for " stringByAppendingString:MissingSans]], @"Each pop-up is labelled for VoiceOver");
    [sans selectItemWithTitle:@"Helvetica Neue"]; [serif selectItemWithTitle:@"Kalam"];
    Check([sheet.replacements isEqual:(@{MissingSans: @"Helvetica Neue", MissingSerif: @"Kalam"})], [NSString stringWithFormat:@"Replacements %@", sheet.replacements]);
    NSArray *before = Texts(graph);
    NSUndoManager *undo = document.undoManager;
    Check([document.editor replaceMissingFontFamilies:sheet.replacements], @"Replace Fonts changes text"); Drain();
    Check(graph.missingFontFamilies.count == 0, [NSString stringWithFormat:@"No missing family is left: %@", graph.missingFontFamilies]);
    NSFont *x = FontOf(Label(graph, @"Category")), *y = FontOf(Label(graph, @"Value"));
    Check([x.familyName isEqualToString:@"Helvetica Neue"] && [y.familyName isEqualToString:@"Kalam"], [NSString stringWithFormat:@"Replaced: %@, %@", x.fontName, y.fontName]);
    // Both titles ask for weight 6: Helvetica Neue has it (Medium); Kalam has only 5 and 9 and takes the nearer.
    Check(x.pointSize == 15 && y.pointSize == 15 && [NSFontManager.sharedFontManager weightOfFont:x] == 6, [NSString stringWithFormat:@"Size and the requested weight kept where the family has it: %@ %g, %@ %g", x.fontName, x.pointSize, y.fontName, y.pointSize]);
    Check([FontOf(Label(graph, @"Category 1")).familyName isEqualToString:@"Kalam"] && [FontOf(Label(graph, @"Category 2")).familyName isEqualToString:@"Helvetica Neue"], @"Text in installed families is untouched");
    Check(undo.canUndo && [undo.undoActionName isEqualToString:@"Replace Fonts"] && document.isDocumentEdited, [NSString stringWithFormat:@"One undo step named Replace Fonts, got '%@'", undo.undoActionName]);
    [undo undo]; Drain();
    Check(!undo.canUndo && [Texts(graph) isEqualToArray:before] && [graph.missingFontFamilies isEqual:missing], @"One undo restores every text, missing families included");
    [undo redo]; Drain();
    Check(graph.missingFontFamilies.count == 0 && [FontOf(Label(graph, @"Value")).familyName isEqualToString:@"Kalam"], @"Redo replaces again");
    Save(document, FileURL(@"replaced.graphink"));
    NSCountedSet *replaced = Families(FileURL(@"replaced.graphink"));
    Check([replaced countForObject:MissingSans] == 0 && [replaced countForObject:MissingSerif] == 0 && [replaced countForObject:@"Kalam"] == 2, [@"Saved after Replace Fonts: " stringByAppendingString:Describe(replaced)]);
    Check(![document.editor replaceMissingFontFamilies:@{MissingSans: @"Helvetica Neue"}] && [undo.undoActionName isEqualToString:@"Replace Fonts"], @"Nothing left to replace registers nothing");
    puts("PASS replace fonts: every use changes in one undo step named Replace Fonts; undo restores them, redo replaces again");

    // Documents without missing fonts: every example, and a Sketch preset document (all text in the
    // bundled Kalam) saved and reopened.
    NSUInteger examples = 0;
    NSDirectoryEnumerator *walk = [NSFileManager.defaultManager enumeratorAtPath:[Root stringByAppendingPathComponent:@"Examples"]];
    for (NSString *path in walk) {
        if (![path.pathExtension isEqualToString:@"graphink"]) continue;
        GraphDocument *example = Open([NSURL fileURLWithPath:[[Root stringByAppendingPathComponent:@"Examples"] stringByAppendingPathComponent:path]]);
        Check(example.editor.graph.missingFontFamilies.count == 0, [NSString stringWithFormat:@"%@ uses no missing font: %@", path, example.editor.graph.missingFontFamilies]);
        examples++;
    }
    Check(examples >= 30, [NSString stringWithFormat:@"Examples found: %lu", (unsigned long)examples]);
    GraphDocument *sketch = Open([NSURL fileURLWithPath:[Root stringByAppendingPathComponent:@"Examples/Templates/bar-chart.graphink"]]);
    Check([sketch.editor applyStylePreset:1], @"Sketch preset applies"); Drain();
    Save(sketch, FileURL(@"sketch.graphink"));
    Check([Families(FileURL(@"sketch.graphink")) countForObject:@"Kalam"] > 5, [@"Sketch document families: " stringByAppendingString:Describe(Families(FileURL(@"sketch.graphink")))]);
    Check(Open(FileURL(@"sketch.graphink")).editor.graph.missingFontFamilies.count == 0, @"A document in the bundled Kalam reports no missing font");
    printf("PASS no missing fonts: %lu example documents and a Sketch document in Kalam report none\n", (unsigned long)examples);
}

#pragma mark - Windows

static const NSRect Screen = {{0, 0}, {1440, 875}};
static GraphWindowController *OpenWindow(GraphDocument *document) {
    for (NSString *key in @[@"LastFrameString", @"LastCanvasSize"]) [[OFPreferenceWrapper sharedPreferenceWrapper] removeObjectForKey:key];
    [(NSDocumentController *)NSDocumentController.sharedDocumentController addDocument:document];
    [document makeWindowControllers];
    GraphWindowController *owner = document.windowControllers.firstObject;
    Check(owner.window != nil && !owner.window.visible, @"Nib window loaded and not shown");
    [owner chooseInitialWindowFrameInVisibleFrame:Screen];
    [owner refreshInspectors];
    Drain();
    return owner;
}
static NSButton *FontButton(GraphWindowController *owner, RSGraphView *view, RSGraphElement *selection) {
    RSInspectorSidebar *sidebar = [owner inspectorSidebar];
    Check([sidebar selectSection:0], @"Style section");
    [view setSelection:selection]; Drain();
    [owner refreshInspectors]; Drain();
    id inspector = [sidebar tabWithIdentifier:@"com.graphsketcher.GraphSketcher.inspector.style"].inspector;
    NSButton *button = [inspector valueForKey:@"fontButton"];
    Check([button isKindOfClass:NSButton.class] && button.window == owner.window, @"The Style inspector's Font button is in the document's sidebar");
    return button;
}
static NSButton *CurrentFontButton(GraphWindowController *owner) {
    return [[[owner inspectorSidebar] tabWithIdentifier:@"com.graphsketcher.GraphSketcher.inspector.style"].inspector valueForKey:@"fontButton"];
}
// A view as the window draws it (what is behind it included), saved as evidence.
static NSBitmapImageRep *Snapshot(NSView *view, NSString *name) {
    NSView *root = view.window.contentView ?: view;
    NSRect rect = [view convertRect:view.bounds toView:root];
    NSBitmapImageRep *image = [root bitmapImageRepForCachingDisplayInRect:rect];
    [root cacheDisplayInRect:rect toBitmapImageRep:image];
    [[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToURL:FileURL(name) atomically:YES];
    return image;
}
// Where Auto Layout places a view (its text or bezel, without the frame's inset), in another view.
static NSRect Aligned(NSView *view, NSView *in) { return [view.superview convertRect:[view alignmentRectForFrame:view.frame] toView:in]; }
// WCAG 2.1 relative luminance and contrast ratio, from sRGB components.
static CGFloat Linear(CGFloat c) { return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4); }
static CGFloat RelativeLuminance(NSColor *color) {
    NSColor *rgb = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    return 0.2126 * Linear(rgb.redComponent) + 0.7152 * Linear(rgb.greenComponent) + 0.0722 * Linear(rgb.blueComponent);
}
static CGFloat ContrastRatio(NSColor *a, NSColor *b) {
    CGFloat x = RelativeLuminance(a), y = RelativeLuminance(b);
    return (MAX(x, y) + 0.05) / (MIN(x, y) + 0.05);
}
// A (possibly translucent) color drawn over an opaque one.
static NSColor *Over(NSColor *top, NSColor *bottom) {
    NSColor *t = [top colorUsingColorSpace:NSColorSpace.sRGBColorSpace], *b = [bottom colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    CGFloat a = t.alphaComponent;
    return [NSColor colorWithSRGBRed:a * t.redComponent + (1 - a) * b.redComponent green:a * t.greenComponent + (1 - a) * b.greenComponent blue:a * t.blueComponent + (1 - a) * b.blueComponent alpha:1];
}
static NSColor *Resolved(NSColor *color, NSAppearance *appearance) {
    __block NSColor *value = nil;
    [appearance performAsCurrentDrawingAppearance:^{ value = [[color colorUsingColorSpace:NSColorSpace.sRGBColorSpace] retain]; }];
    return [value autorelease];
}

static void CheckWindows(void) {
    NSURL *fixture = MakeFixture();
    GraphDocument *document = Open(fixture);
    GraphWindowController *owner = OpenWindow(document);
    RSGraph *graph = document.editor.graph;
    Substitute = [[graph.missingFontFamilies[MissingSans] copy] autorelease];
    ClearHistory(document);
    NSWindow *window = owner.window;
    RSMissingFontsBar *bar = owner.missingFontsBar;
    RSGraphView *view = [owner valueForKey:@"_graphView"];
    NSScrollView *scroll = [owner valueForKey:@"_graphScrollView"];
    NSView *container = [owner valueForKey:@"_canvasContainer"];

    // The bar: shown when the document opens, at the top of the canvas, above the scroll view.
    NSString *expected = [NSString stringWithFormat:@"This document uses fonts that aren’t installed: %@, %@. They’re shown in %@.", MissingSans, MissingSerif, Substitute];
    Check(owner.missingFontsBarVisible && !bar.hidden && bar.superview == container, @"The bar is shown when the document opens");
    Check([bar.messageField.stringValue isEqualToString:expected], [@"Bar text: " stringByAppendingString:bar.messageField.stringValue]);
    Check(NSMaxY(bar.frame) == NSHeight(container.bounds) && NSWidth(bar.frame) == NSWidth(container.bounds) && NSMaxY(scroll.frame) == NSMinY(bar.frame) && NSMinY(scroll.frame) == WINDOW_BOTTOM_BAR_HEIGHT && NSHeight(bar.frame) >= 34,
          [NSString stringWithFormat:@"Bar %@ above the canvas %@ in %@", NSStringFromRect(bar.frame), NSStringFromRect(scroll.frame), NSStringFromRect(container.bounds)]);
    Check(![bar isDescendantOf:view] && ![view isDescendantOf:bar], @"The bar is not part of the graph view, so it is never drawn in exports");
    Check(NSContainsRect(bar.bounds, bar.replaceButton.frame) && NSContainsRect(bar.bounds, bar.dismissButton.frame) && NSMaxX(bar.replaceButton.frame) <= NSMinX(bar.dismissButton.frame) && !NSIntersectsRect(bar.messageField.frame, bar.replaceButton.frame), @"Message, Replace Fonts… and Dismiss fit in the bar, in that order");
    // Keyboard: both buttons are in the window's key view loop.
    [window recalculateKeyViewLoop];
    NSMutableSet *loop = [NSMutableSet set];
    NSView *key = window.contentView;
    for (int step = 0; key && step < 2000 && ![loop containsObject:key]; step++) { [loop addObject:key]; key = key.nextKeyView; }
    Check([loop containsObject:bar.replaceButton] && [loop containsObject:bar.dismissButton], @"Replace Fonts… and Dismiss are in the key view loop");
    Check([owner.window.firstResponder isKindOfClass:NSView.class] ? ![(NSView *)owner.window.firstResponder isDescendantOf:bar] : YES, @"Opening the document does not move focus into the bar");
    // VoiceOver: one group with the message and two buttons; the symbol is decorative.
    Check(bar.isAccessibilityElement && [bar.accessibilityRole isEqualToString:NSAccessibilityGroupRole] && [bar.accessibilityLabel isEqualToString:@"Missing fonts"] && [bar.accessibilityHelp isEqualToString:expected], @"The bar is a labelled group");
    NSMutableArray *roles = [NSMutableArray array];
    for (id child in NSAccessibilityUnignoredChildren(bar.accessibilityChildren)) [roles addObject:[child accessibilityRole] ?: @"?"];
    [roles sortUsingSelector:@selector(compare:)];
    Check([roles isEqualToArray:(@[NSAccessibilityButtonRole, NSAccessibilityButtonRole, NSAccessibilityStaticTextRole])], [NSString stringWithFormat:@"Accessibility children: %@", roles]);
    Check([[bar.replaceButton accessibilityLabel] isEqualToString:@"Replace Fonts…"] && [[bar.dismissButton accessibilityLabel] isEqualToString:@"Dismiss"], @"The buttons read their titles");
    // Light and dark: the header material and the label color; the message meets WCAG AA (4.5:1) on
    // the bar as the window draws it.
    Check([[bar.subviews.firstObject className] isEqualToString:@"NSVisualEffectView"] && [(NSVisualEffectView *)bar.subviews.firstObject material] == NSVisualEffectMaterialHeaderView && bar.messageField.textColor == NSColor.labelColor, @"Header material and the label color");
    for (NSAppearanceName name in @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]) {
        window.appearance = [NSAppearance appearanceNamed:name];
        Check([[bar.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] isEqualToString:name], [@"The bar follows the window's appearance: " stringByAppendingString:name]);
        [window.contentView layoutSubtreeIfNeeded]; [window.contentView displayIfNeeded];
        NSString *mode = [name isEqualToString:NSAppearanceNameAqua] ? @"light" : @"dark";
        NSBitmapImageRep *image = Snapshot(bar, [NSString stringWithFormat:@"bar-%@.png", mode]);
        // The bar's own background, left of the triangle, halfway down (the image's y runs downwards).
        NSColor *background = [image colorAtX:(NSInteger)(image.pixelsWide * 4 / NSWidth(bar.bounds)) y:image.pixelsHigh / 2];
        NSColor *text = Over(Resolved(NSColor.labelColor, bar.effectiveAppearance), background);
        NSColor *around = Resolved(NSColor.windowBackgroundColor, bar.effectiveAppearance);
        CGFloat ratio = ContrastRatio(text, background);
        NSColor *b = [background colorUsingColorSpace:NSColorSpace.sRGBColorSpace], *w = [around colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
        printf("CONTRAST %s: message %.2f:1 on the bar (sRGB %.0f,%.0f,%.0f; window %.0f,%.0f,%.0f)\n", mode.UTF8String, ratio, 255 * b.redComponent, 255 * b.greenComponent, 255 * b.blueComponent, 255 * w.redComponent, 255 * w.greenComponent, 255 * w.blueComponent);
        Check(ratio >= 4.5, [NSString stringWithFormat:@"%@: the message's contrast %.2f:1 is below WCAG AA 4.5:1", mode, ratio]);
    }
    window.appearance = nil;
    puts("PASS bar: shown above the canvas with the families and substitute, in the key view loop, a labelled group for VoiceOver; the message at WCAG AA contrast on the header material in light and dark");

    // Inspector: the selected label's font field marks the missing family.
    NSButton *font = FontButton(owner, view, Label(graph, @"Category"));
    Check([font.title isEqualToString:[MissingSans stringByAppendingString:@" (missing)..."]] && font.image != nil && font.imagePosition == NSImageLeading && font.lineBreakMode == NSLineBreakByTruncatingMiddle,
          [NSString stringWithFormat:@"Missing state: '%@' image %d", font.title, font.image != nil]);
    Check([font.toolTip containsString:MissingSans] && [font.toolTip containsString:Substitute] && [font.accessibilityHelp isEqualToString:font.toolTip], [@"Missing tooltip: " stringByAppendingString:font.toolTip ?: @""]);
    font = FontButton(owner, view, Label(graph, @"Category 1"));
    Check([font.title hasPrefix:@"Kalam"] && ![font.title containsString:@"(missing)"] && font.image == nil, [@"Kalam: " stringByAppendingString:font.title]);
    font = FontButton(owner, view, Label(graph, @"Category 2"));
    Check(![font.title containsString:@"(missing)"] && font.image == nil && [font.toolTip isEqualToString:@"Click to change the font style."], [@"Installed font: " stringByAppendingString:font.title]);
    font = FontButton(owner, view, Label(graph, @"Value"));
    Check([font.title isEqualToString:[MissingSerif stringByAppendingString:@" (missing)..."]], [@"Second family: " stringByAppendingString:font.title]);
    puts("PASS inspector: the font field shows \"Family (missing)...\" with a warning symbol for a selected label in a missing family, and plain names otherwise");

    // Replace Fonts… (what the sheet's Replace does), undo, redo: the bar follows.
    RSReplaceFontsSheet *sheet = [[[RSReplaceFontsSheet alloc] initWithMissingFamilies:graph.missingFontFamilies] autorelease];
    Check(sheet.window.defaultButtonCell != nil && [sheet.window.defaultButtonCell.title isEqualToString:@"Replace"] && sheet.window.initialFirstResponder == sheet.popUpButtons[MissingSans], @"Return replaces; the first pop-up has focus");
    // The sheet's layout: everything inside 20 pt margins; labels right-aligned on one edge and the
    // pop-ups on one leading edge, reaching the right margin; Cancel then Replace at the bottom right.
    NSView *sheetContent = sheet.window.contentView;
    NSButton *cancelButton = nil, *replaceButton = (NSButton *)sheet.window.defaultButtonCell.controlView;
    NSMutableArray *rowLabels = [NSMutableArray array];
    for (NSView *each in sheetContent.subviews)
        if ([each isKindOfClass:NSButton.class] && [[(NSButton *)each title] isEqualToString:@"Cancel"]) cancelButton = (NSButton *)each;
    Check(cancelButton && [cancelButton.keyEquivalent isEqualToString:@"\033"], @"Esc cancels the sheet");
    for (NSAppearanceName name in @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]) {
        sheet.window.appearance = [NSAppearance appearanceNamed:name];
        [sheetContent layoutSubtreeIfNeeded];
        NSRect bounds = sheetContent.bounds, inside = NSInsetRect(bounds, 20, 20);
        for (NSView *each in sheetContent.subviews)
            Check(NSContainsRect(NSInsetRect(inside, -0.5, -0.5), Aligned(each, sheetContent)), [NSString stringWithFormat:@"%@ %@ lies inside the 20 pt margins of %@", each.className, NSStringFromRect(Aligned(each, sheetContent)), NSStringFromRect(bounds)]);
        NSGridView *grid = nil;
        for (NSView *each in sheetContent.subviews) if ([each isKindOfClass:NSGridView.class]) grid = (NSGridView *)each;
        Check(grid && grid.numberOfRows == 2 && fabs(NSMaxX(Aligned(grid, sheetContent)) - NSMaxX(inside)) < 0.5, @"The rows reach the right margin");
        [rowLabels removeAllObjects];
        NSMutableSet *labelEdges = [NSMutableSet set], *popUpEdges = [NSMutableSet set], *popUpEnds = [NSMutableSet set];
        for (NSInteger row = 0; row < grid.numberOfRows; row++) {
            NSView *label = [grid cellAtColumnIndex:0 rowIndex:row].contentView, *popUp = [grid cellAtColumnIndex:1 rowIndex:row].contentView;
            NSRect l = Aligned(label, sheetContent), p = Aligned(popUp, sheetContent);
            [labelEdges addObject:@(round(NSMaxX(l) * 2))]; [popUpEdges addObject:@(round(NSMinX(p) * 2))]; [popUpEnds addObject:@(round(NSMaxX(p) * 2))];
            Check([label isKindOfClass:NSTextField.class] && [(NSTextField *)label alignment] == NSTextAlignmentRight && NSMaxX(l) <= NSMinX(p) && NSMaxX(p) <= NSMaxX(inside) + 0.5, [NSString stringWithFormat:@"Row %ld: label %@, pop-up %@", (long)row, NSStringFromRect(l), NSStringFromRect(p)]);
            [rowLabels addObject:[(NSTextField *)label stringValue]];
        }
        Check(labelEdges.count == 1 && popUpEdges.count == 1 && popUpEnds.count == 1, [NSString stringWithFormat:@"Labels right-aligned on one edge %@, pop-ups on one leading edge %@ and one trailing edge %@", labelEdges, popUpEdges, popUpEnds]);
        NSRect c = Aligned(cancelButton, sheetContent), r = Aligned(replaceButton, sheetContent);
        Check(fabs(NSMaxX(r) - NSMaxX(inside)) < 0.5 && fabs(NSMinY(r) - NSMinY(inside)) < 0.5 && NSMaxX(c) < NSMinX(r) && fabs(NSMinY(c) - NSMinY(r)) < 1 && NSMinX(c) > NSMidX(bounds) - 40,
              [NSString stringWithFormat:@"Buttons at the bottom right, Replace rightmost: Cancel %@, Replace %@ in %@", NSStringFromRect(c), NSStringFromRect(r), NSStringFromRect(bounds)]);
        NSString *mode = [name isEqualToString:NSAppearanceNameAqua] ? @"light" : @"dark";
        // The whole sheet window as its frame view draws it (the content view has no background).
        NSView *frameView = sheetContent.superview;
        NSBitmapImageRep *sheetImage = [frameView bitmapImageRepForCachingDisplayInRect:frameView.bounds];
        [frameView cacheDisplayInRect:frameView.bounds toBitmapImageRep:sheetImage];
        [[sheetImage representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToURL:FileURL([NSString stringWithFormat:@"sheet-%@.png", mode]) atomically:YES];
    }
    sheet.window.appearance = nil;
    Check([rowLabels isEqualToArray:(@[[MissingSans stringByAppendingString:@":"], [MissingSerif stringByAppendingString:@":"]])], [NSString stringWithFormat:@"Row labels %@", rowLabels]);
    puts("PASS sheet layout: 20 pt margins all round, labels right-aligned and pop-ups on one edge, Cancel then Replace at the bottom right, light and dark");
    [view setSelection:Label(graph, @"Category")]; Drain();
    [sheet.popUpButtons[MissingSans] selectItemWithTitle:@"Helvetica Neue"]; [sheet.popUpButtons[MissingSerif] selectItemWithTitle:@"Helvetica Neue"];
    NSRect fullCanvas = NSMakeRect(0, WINDOW_BOTTOM_BAR_HEIGHT, NSWidth(container.bounds), NSHeight(container.bounds) - WINDOW_BOTTOM_BAR_HEIGHT);
    Check([owner applyFontReplacements:sheet.replacements], @"Replace applies"); Drain();
    NSUndoManager *undo = document.undoManager;
    Check(!owner.missingFontsBarVisible && NSEqualRects(scroll.frame, fullCanvas), [NSString stringWithFormat:@"The bar goes away when no missing family is left; canvas %@", NSStringFromRect(scroll.frame)]);
    Check([undo.undoActionName isEqualToString:@"Replace Fonts"], @"One undo step named Replace Fonts");
    font = FontButton(owner, view, Label(graph, @"Category"));
    Check([font.title hasPrefix:@"Helvetica Neue"] && font.image == nil, [@"After Replace Fonts: " stringByAppendingString:font.title]);
    [undo undo]; Drain();
    Check(owner.missingFontsBarVisible && [bar.messageField.stringValue isEqualToString:expected] && !undo.canUndo, @"Undo brings the missing families and the bar back");
    Check([CurrentFontButton(owner).title containsString:@"(missing)"], [@"The inspector follows undo with the selection unchanged: " stringByAppendingString:CurrentFontButton(owner).title]);
    [undo redo]; Drain();
    Check(!owner.missingFontsBarVisible && ![CurrentFontButton(owner).title containsString:@"(missing)"], @"Redo hides the bar again and the inspector follows");
    [undo undo]; Drain();
    puts("PASS replace fonts in the window: the bar goes away, undo brings it back, redo hides it");

    // Dismiss: the bar goes; the document keeps its fonts and the bar stays hidden for this window.
    [owner dismissMissingFontsBar:bar.dismissButton]; Drain();
    Check(!owner.missingFontsBarVisible && NSEqualRects(scroll.frame, fullCanvas) && graph.missingFontFamilies.count == 2, @"Dismiss hides the bar and keeps the fonts");
    [Label(graph, @"Category 2") setFontSize:16]; Drain();
    Check(!owner.missingFontsBarVisible, @"A dismissed bar stays hidden after edits");
    puts("PASS dismiss: the bar is hidden for this window and the missing families are kept");

    // Edit ▸ Font ▸ Replace Fonts… after Dismiss: the window passes the action to its controller, which
    // begins the same sheet on this window; Replace in it replaces every missing family and the item
    // is then disabled; undo enables it again and the dismissed bar never comes back. AppKit attaches
    // no sheet to a window that is never shown, so the sheet's -beginSheetModalForWindow: is recorded
    // instead of attaching it.
    NSMenuItem *menuItem = [[[NSMenuItem alloc] initWithTitle:@"Replace Fonts…" action:@selector(replaceMissingFonts:) keyEquivalent:@""] autorelease];
    Check([owner validateMenuItem:menuItem], @"Replace Fonts… is enabled after Dismiss");
    Method begin = class_getInstanceMethod(RSReplaceFontsSheet.class, @selector(beginSheetModalForWindow:completionHandler:));
    IMP original = method_setImplementation(begin, imp_implementationWithBlock(^(RSReplaceFontsSheet *sheet, NSWindow *parent, void (^handler)(NSDictionary *)) {
        Check(BegunSheet == nil, @"Replace Fonts… begins one sheet");
        BegunSheet = [sheet retain]; BegunParent = parent;
        [sheet setValue:[[handler copy] autorelease] forKey:@"_handler"];  // what the real method keeps for -replace:
    }));
    Check([window tryToPerform:@selector(replaceMissingFonts:) with:menuItem], @"The document window passes Replace Fonts… to its controller");
    method_setImplementation(begin, original);
    Check(BegunSheet != nil && BegunParent == window, [NSString stringWithFormat:@"The menu item begins the Replace Fonts sheet on the document's window: %@ on %@", BegunSheet, BegunParent]);
    Check([[NSSet setWithArray:BegunSheet.popUpButtons.allKeys] isEqual:[NSSet setWithObjects:MissingSans, MissingSerif, nil]] && [[BegunSheet.popUpButtons[MissingSans] titleOfSelectedItem] isEqualToString:Substitute], @"The sheet lists both missing families with the substitute selected");
    [BegunSheet replace:nil]; Drain();
    [BegunSheet release]; BegunSheet = nil;
    Check(graph.missingFontFamilies.count == 0 && [undo.undoActionName isEqualToString:@"Replace Fonts"], [NSString stringWithFormat:@"Replace in the sheet opened from the menu replaces every missing family: %@", graph.missingFontFamilies]);
    Check(![owner validateMenuItem:menuItem] && !owner.missingFontsBarVisible, @"Nothing left to replace: the item is disabled");
    [undo undo]; Drain();
    Check(graph.missingFontFamilies.count == 2 && [owner validateMenuItem:menuItem] && !owner.missingFontsBarVisible, @"Undo enables the item again; the dismissed bar stays hidden");
    puts("PASS replace fonts from the menu: Edit > Font > Replace Fonts... after Dismiss begins the sheet on the document's window, Replace applies, and the item is disabled once nothing is missing");
    [document close]; Drain();

    // A document without missing fonts has no bar and the whole canvas.
    GraphDocument *plain = Open([NSURL fileURLWithPath:[Root stringByAppendingPathComponent:@"Examples/Templates/bar-chart.graphink"]]);
    GraphWindowController *plainOwner = OpenWindow(plain);
    NSView *plainContainer = [plainOwner valueForKey:@"_canvasContainer"];
    Check(!plainOwner.missingFontsBarVisible && NSMaxY([[plainOwner valueForKey:@"_graphScrollView"] frame]) == NSHeight(plainContainer.bounds), @"No bar for a document whose fonts are installed");
    [plain close]; Drain();
    puts("PASS no bar for a document without missing fonts");
    for (NSWindow *each in [NSApplication sharedApplication].windows) Check(!each.visible, [@"No window was shown: " stringByAppendingString:each.title]);
}

int main(int argc, const char *argv[]) {
    int status = 0;
    @autoreleasepool { @try {
        Check(argc >= 4, @"Usage: checks EVIDENCE_DIR windowless|windows REPOSITORY_ROOT");
        Directory = @(argv[1]); Root = @(argv[3]);
        BOOL windows = !strcmp(argv[2], "windows");
        [(Class)NSBundle.mainBundle.principalClass sharedApplication];
        [[FixtureDocumentController alloc] init];
        Check([NSBundle.mainBundle.bundleIdentifier hasPrefix:@"com.graphink.missingfontschecks."], @"Unique fixture domain required");
        NSString *domain = NSBundle.mainBundle.bundleIdentifier;
        CFPreferencesSetAppValue(CFSTR("MissingFontsIsolationProbe"), (CFStringRef)domain, kCFPreferencesCurrentApplication);
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);
        id probe = [(id)CFPreferencesCopyAppValue(CFSTR("MissingFontsIsolationProbe"), (CFStringRef)domain) autorelease];
        Check([probe isEqual:domain], @"Current-application defaults did not route to the unique fixture domain");
        NSError *error = nil;
        Check(RSRegisterStyleFonts(NSBundle.mainBundle, &error), [NSString stringWithFormat:@"The bundled fonts register as main.m does: %@", error]);
        OFController *lifecycle = OFController.sharedController;
        Check([lifecycle isKindOfClass:NSClassFromString(@"AppController")], @"OFControllerClass is the production AppController");
        [lifecycle didInitialize]; [lifecycle startedRunning];
        if (windows) {
            Check([NSApplication sharedApplication].delegate == nil, @"No application delegate before the fixture sets one");
            [NSApplication sharedApplication].delegate = (id <NSApplicationDelegate>)lifecycle;
            CheckWindows();
        } else {
            CheckWindowless();
            Check([NSApplication sharedApplication].windows.count == 0, [NSString stringWithFormat:@"No window was created, found %@", [NSApplication sharedApplication].windows]);
        }
        Check([lifecycle requestTermination] == OFControllerTerminateNow, @"Fixture lifecycle refused termination");
        [lifecycle willTerminate];
        printf("PASS missing fonts checks (%s)\n", windows ? "offscreen windows, never shown" : "windowless");
    } @catch (NSException *exception) {
        NSLog(@"FAIL missing fonts: %@", exception); status = 1;
    } }
    return status;
}

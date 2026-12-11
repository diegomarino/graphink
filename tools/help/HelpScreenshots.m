// The screenshots of Graphink Help (GraphSketcher/App/English.lproj/Graphink Help/images), drawn by
// the app's own objects. Run by tools/help/capture-screenshots.py, which links the objects of a Debug
// build into a throwaway fixture app. Documents open as untitled copies, as File ▸ New From does, into
// nib-loaded document windows that are never shown; each view is drawn into a 2x bitmap with
// -cacheDisplayInRect:toBitmapImageRep:, in the light appearance. Nothing is captured from the screen,
// nothing is saved over a document, and the general pasteboard is never touched: pasting reads a
// private pasteboard. No application delegate launch, no visible window.
#import "GraphDocument.h"
#import "GraphWindowController.h"
#import "RSCommandLineTool.h"
#import "RSGraphView.h"
#import "RSInspectorSidebar.h"
#import "RSMissingFonts.h"
#import "RSMode.h"
#import "RSModernImages.h"
#import "RSNewFromCatalog.h"
#import "RSPageGeometry.h"
#import "RSStylePresets.h"
#import <GraphSketcherModel/RSGraph.h>
#import <GraphSketcherModel/RSGraphArchive.h>
#import <GraphSketcherModel/RSGraphEditor.h>
#import <GraphSketcherModel/RSGroup.h>
#import <GraphSketcherModel/RSLine.h>
#import <GraphSketcherModel/RSTextLabel.h>
#import <GraphSketcherModel/RSUndoer.h>
#import <OmniFoundation/OFController.h>
#import <OmniFoundation/OFPreference.h>
#import <objc/runtime.h>

@interface FixtureDocumentController : NSDocumentController
@end
@implementation FixtureDocumentController
- (id)makeUntitledDocumentOfType:(NSString *)typeName error:(NSError **)outError {
    return [[[GraphDocument alloc] initWithType:RSGraphFileType error:outError] autorelease];
}
@end
@interface GraphWindowController (HelpScreenshots)
- (RSInspectorSidebar *)inspectorSidebar;
- (void)setStatusMessage:(NSString *)message;
@end

static NSString *Directory, *Root;
static NSPasteboard *PrivatePasteboard;
static NSMutableArray *Written;

static void Check(BOOL condition, NSString *message) {
    if (!condition) [NSException raise:@"HelpScreenshotFailure" format:@"%@", message];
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

// Paste reads +[NSPasteboard generalPasteboard]; point it at a private one for the whole run.
static NSPasteboard *PrivateGeneralPasteboard(id self, SEL _cmd) { return PrivatePasteboard; }

static NSString *Path(NSString *path) { return path.isAbsolutePath ? path : [Root stringByAppendingPathComponent:path]; }

// A rectangle of a view, as its window draws it (what is behind it included), at exactly 2 pixels per point.
static void Write(NSView *view, NSRect rect, NSString *name) {
    NSView *root = view.window.contentView.superview ?: view;
    rect = NSIntegralRect([view convertRect:rect toView:root]);
    [view.window.contentView layoutSubtreeIfNeeded];
    [root displayIfNeeded];
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)(2 * NSWidth(rect)) pixelsHigh:(NSInteger)(2 * NSHeight(rect)) bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0] autorelease];
    rep.size = rect.size;
    [root cacheDisplayInRect:rect toBitmapImageRep:rep];
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    Check(png.length > 0, [@"PNG for " stringByAppendingString:name]);
    NSString *file = [name stringByAppendingPathExtension:@"png"];
    Check([png writeToFile:[Directory stringByAppendingPathComponent:file] atomically:YES], [@"Writing " stringByAppendingString:file]);
    [Written addObject:file];
    printf("WROTE %s %.0f x %.0f pt\n", file.UTF8String, NSWidth(rect), NSHeight(rect));
}
static void WriteView(NSView *view, NSString *name) { Write(view, view.bounds, name); }
// The whole canvas, drawn by the graph view alone (never clipped by the window), at 2 pixels per point,
// or 1 for canvases wider than 600 points, which the help shows at half size.
static void WriteCanvas(RSGraphView *view, NSString *name) {
    CGFloat scale = NSWidth(view.bounds) > 600 ? 1 : 2;
    [view.window.contentView layoutSubtreeIfNeeded];
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)(scale * NSWidth(view.bounds)) pixelsHigh:(NSInteger)(scale * NSHeight(view.bounds)) bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0] autorelease];
    rep.size = view.bounds.size;
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    NSString *file = [name stringByAppendingPathExtension:@"png"];
    Check([[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[Directory stringByAppendingPathComponent:file] atomically:YES], [@"Writing " stringByAppendingString:file]);
    [Written addObject:file];
    printf("WROTE %s canvas %.0f x %.0f pt at %.0fx\n", file.UTF8String, NSWidth(view.bounds), NSHeight(view.bounds), scale);
}

static const NSRect Screen = {{0, 0}, {1440, 875}};
static GraphDocument *OpenCopy(NSString *relative, NSString *title) {
    NSError *error = nil;
    NSURL *url = [NSURL fileURLWithPath:Path(relative)];
    GraphDocument *document = (GraphDocument *)[NSDocumentController.sharedDocumentController openUntitledCopyOfURL:url displayName:title ofType:RSGraphFileType display:NO error:&error];
    Check([document isKindOfClass:GraphDocument.class], [NSString stringWithFormat:@"%@ opens: %@", relative, error]);
    return document;
}
static GraphDocument *NewDocument(NSString *title) {
    NSError *error = nil;
    GraphDocument *document = [NSDocumentController.sharedDocumentController makeUntitledDocumentOfType:RSGraphFileType error:&error];
    Check(document != nil, [NSString stringWithFormat:@"New document: %@", error]);
    [document setDisplayName:title];
    [NSDocumentController.sharedDocumentController addDocument:document];
    return document;
}
static GraphWindowController *Window(GraphDocument *document, NSSize contentSize) {
    for (NSString *key in @[@"LastFrameString", @"LastCanvasSize"]) [[OFPreferenceWrapper sharedPreferenceWrapper] removeObjectForKey:key];
    [document makeWindowControllers];
    GraphWindowController *owner = document.windowControllers.firstObject;
    Check(owner.window != nil && !owner.window.visible, @"Nib window loaded and not shown");
    owner.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    [owner chooseInitialWindowFrameInVisibleFrame:Screen];
    if (contentSize.width > 0) [owner.window setContentSize:contentSize];
    [owner refreshInspectors];
    [owner setStatusMessage:messageForCanvasSize(document.editor.graph.canvasSize)];  // as -updateWindowSize does
    Drain();
    return owner;
}
static RSGraphView *GraphView(GraphWindowController *owner) { return [owner valueForKey:@"_graphView"]; }
static void Zoom(GraphWindowController *owner, NSString *title) {
    NSPopUpButton *zoom = [owner valueForKey:@"_viewportZoom"];
    [zoom selectItemWithTitle:title];
    [owner changeViewportZoom:zoom];
    Drain();
}
static void Select(GraphWindowController *owner, RSGraphElement *selection) {
    [GraphView(owner) setSelection:selection];
    Drain();
    [owner refreshInspectors];
    Drain();
}
static void Section(GraphWindowController *owner, NSUInteger section) {
    Check([[owner inspectorSidebar] selectSection:section], @"Sidebar section");
    [owner refreshInspectors];
    Drain();
}
static NSView *Sidebar(GraphWindowController *owner) { return [owner inspectorSidebar].view; }
static void Clean(GraphDocument *document) {
    [document.undoer endRepetitiveUndo];
    Drain();
    [document.undoManager removeAllActions];
    [document updateChangeCount:NSChangeCleared];
}
static void Paste(GraphWindowController *owner, NSString *table) {
    [PrivatePasteboard clearContents];
    [PrivatePasteboard setString:table forType:NSPasteboardTypeString];
    [GraphView(owner) paste:nil];
    Drain();
}
static RSTextLabel *Label(RSGraph *graph, NSString *text) {
    for (RSTextLabel *label in graph.allTextLabels)
        if ([label.text isEqualToString:text]) return label;
    Check(NO, [@"No label " stringByAppendingString:text]);
    return nil;
}
static RSLine *LineLabelled(RSGraph *graph, NSString *text) {
    RSGraphElement *owner = Label(graph, text).owner;
    Check([owner isKindOfClass:RSLine.class], [@"Label owned by a line: " stringByAppendingString:text]);
    return (RSLine *)owner;
}

static NSString * const Scores = @"Hours studied\tTest score\n1\t52\n1.5\t58\n2\t55\n2.5\t63\n3\t61\n3.5\t70\n4\t68\n4.5\t74\n5\t79\n5.5\t77\n6\t85\n";

static void CaptureAll(void) {
    RSGraphView *view;

    // The welcome document, the whole window with the Style section of the sidebar.
    GraphDocument *welcome = OpenCopy(@"Examples/InitialFTUX/welcome-to-graphink.graphink", @"Welcome to Graphink");
    GraphWindowController *owner = Window(welcome, NSMakeSize(1000, 600));
    Zoom(owner, @"Fit");
    Section(owner, 0);
    Write(owner.window.contentView.superview, owner.window.contentView.superview.bounds, @"window");
    view = GraphView(owner);
    WriteCanvas(view, @"welcome");
    [welcome close];

    // Market equilibrium: drawn lines, a selected line, labels.
    GraphDocument *market = OpenCopy(@"Examples/Templates/market-equilibrium.graphink", @"Market Equilibrium");
    owner = Window(market, NSZeroSize);
    Zoom(owner, @"100%");
    view = GraphView(owner);
    [[RSMode sharedModeController] registerClick:RS_draw];
    WriteCanvas(view, @"draw");
    [[RSMode sharedModeController] registerClick:RS_modify];
    RSGraph *graph = market.editor.graph;
    RSTextLabel *label = Label(graph, @"D");
    RSLine *demand = nil;  // the downward-sloping line
    for (RSLine *line in graph.userLineElements)
        if ((line.endPoint.y - line.startPoint.y) * (line.endPoint.x - line.startPoint.x) < 0) demand = line;
    Check(demand != nil, @"The demand line");
    Select(owner, demand);
    WriteCanvas(view, @"modify");
    Section(owner, 0);
    WriteView(Sidebar(owner), @"inspector-style");
    Select(owner, label);
    WriteCanvas(view, @"text");
    Select(owner, nil);
    Section(owner, 1);
    WriteView(Sidebar(owner), @"inspector-axes");
    Section(owner, 2);
    WriteView(Sidebar(owner), @"inspector-canvas");
    [market close];

    // Fills: the tax incidence lesson.
    GraphDocument *tax = OpenCopy(@"Examples/Microeconomics/03-tax-incidence-and-welfare.graphink", @"Tax Incidence and Welfare");
    owner = Window(tax, NSZeroSize);
    Zoom(owner, @"100%");
    [[RSMode sharedModeController] registerClick:RS_fill];
    WriteCanvas(GraphView(owner), @"fill");
    [[RSMode sharedModeController] registerClick:RS_modify];
    [tax close];

    // A pasted table, its Data Points section, then a best-fit line.
    GraphDocument *scores = NewDocument(@"Test Scores");
    owner = Window(scores, NSZeroSize);
    Zoom(owner, @"100%");
    Paste(owner, Scores);
    view = GraphView(owner);
    graph = scores.editor.graph;
    Check(graph.userVertexElements.count == 11, [NSString stringWithFormat:@"Pasted 11 points, found %lu", (unsigned long)graph.userVertexElements.count]);
    Select(owner, nil);
    WriteCanvas(view, @"paste");
    Section(owner, 3);
    Select(owner, graph.userVertexElements);
    WriteView(Sidebar(owner), @"inspector-data");
    Select(owner, [graph changeLineTypeOf:graph.userVertexElements toConnectMethod:RSConnectLinearRegression]);
    Check(graph.userLineElements.count == 1, @"One best-fit line");
    Select(owner, nil);
    WriteCanvas(view, @"best-fit");
    Clean(scores);
    [scores close];

    // Error bars from median, high and low columns.
    GraphDocument *bars = NewDocument(@"Error Bars");
    owner = Window(bars, NSZeroSize);
    Zoom(owner, @"100%");
    Paste(owner, @"year\tmedian\thigh\tlow\n1940\t52.4\t59.8\t43.2\n1941\t62.6\t66.2\t49.6\n1942\t54.9\t66.5\t51.6\n1943\t79.1\t88.9\t68.8\n1944\t97.6\t104.6\t90.6\n");
    graph = bars.editor.graph;
    Check([graph createErrorBarsWithSelection:graph.userVertexElements] != nil, @"Error bars from three series");
    [bars.editor.mapper scaleAxesForNewObjects:[graph.userVertexElements elements] importingData:NO];
    Select(owner, nil);
    WriteCanvas(GraphView(owner), @"error-bars");
    Clean(bars);
    [bars close];

    // Fonts that aren't installed: the bar chart template with two families no Mac ships.
    NSDictionary *parts = [RSGraphArchive readURL:[NSURL fileURLWithPath:Path(@"Examples/Templates/bar-chart.graphink")] error:NULL];
    NSString *xml = [[[NSString alloc] initWithData:parts[@"xml"] encoding:NSUTF8StringEncoding] autorelease];
    NSString *helvetica = @"<value key=\"font-family\">Helvetica Neue</value>";
    NSArray *runs = [xml componentsSeparatedByString:helvetica];
    Check(runs.count > 3, @"The bar chart template has Helvetica Neue runs");
    NSArray *families = @[@"Graphink Sample Sans", @"Graphink Sample Serif"];
    NSMutableString *fixture = [NSMutableString stringWithString:runs[0]];
    for (NSUInteger index = 1; index < runs.count; index++) {
        [fixture appendString:index <= families.count ? [NSString stringWithFormat:@"<value key=\"font-family\">%@</value>", families[index - 1]] : helvetica];
        [fixture appendString:runs[index]];
    }
    NSString *fixturePath = [Directory stringByAppendingPathComponent:@"missing-fonts.graphink"];
    NSError *error = nil;
    Check([RSGraphArchive writeXML:[fixture dataUsingEncoding:NSUTF8StringEncoding] defaults:parts[@"defaults"] preview:parts[@"preview"] encoding:RSGraphArchiveOPC toURL:[NSURL fileURLWithPath:fixturePath] error:&error], [NSString stringWithFormat:@"Fixture written: %@", error]);
    GraphDocument *fonts = OpenCopy(fixturePath, @"Bar Chart");
    owner = Window(fonts, NSMakeSize(760, 420));
    Check(owner.missingFontsBarVisible, @"The missing fonts bar is shown");
    WriteView(owner.missingFontsBar, @"missing-fonts");
    [fonts close];
    [[NSFileManager defaultManager] removeItemAtPath:fixturePath error:NULL];

    // The resolution part of File ▸ Export's panel, for an A4 page at 300 DPI.
    RSRasterExportAccessory *accessory = [[[RSRasterExportAccessory alloc] initWithCanvasSize:CGSizeMake(595, 842)] autorelease];
    NSWindow *panel = [[[NSWindow alloc] initWithContentRect:accessory.view.bounds styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO] autorelease];
    panel.releasedWhenClosed = NO;
    panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    [panel.contentView addSubview:accessory.view];
    [accessory.resolutionPopUp selectItemAtIndex:[RSRasterExportResolutions() indexOfObject:@300]];
    [accessory changeResolution:accessory.resolutionPopUp];
    Check(accessory.resolution == 300, @"300 DPI chosen");
    WriteView(accessory.view, @"export");
    [panel close];

    // Install Command-Line Tool…: the window as it is for this bundle, with the command shown for
    // Graphink in /Applications (the fixture's own path means nothing to a reader).
    RSCommandLineToolWindowController *installer = [[[RSCommandLineToolWindowController alloc] initWithBundle:NSBundle.mainBundle] autorelease];
    installer.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    NSString *path = RSCommandLineToolPath(NSBundle.mainBundle);
    Check([installer.commandField.stringValue containsString:path], @"The window shows the install command");
    installer.commandField.stringValue = [installer.commandField.stringValue stringByReplacingOccurrencesOfString:path withString:@"/Applications/Graphink.app/Contents/Helpers/graphink"];
    WriteView(installer.window.contentView, @"cli-install");
    [installer close];

    for (NSWindow *each in [NSApplication sharedApplication].windows) Check(!each.visible, [@"No window was shown: " stringByAppendingString:each.title]);
}

// Whole windows, title bar and sidebar included, for the directory screenshots that
// tools/site/press composes (capture-screenshots.py --press).
static const NSSize PressContent = {1280, 780};
static void WriteWindow(GraphWindowController *owner, NSString *name) {
    NSView *frame = owner.window.contentView.superview;
    Write(frame, frame.bounds, name);
}
static void CapturePress(void) {
    // The hero: the tax incidence lesson with its demand line selected and the Style section open.
    GraphDocument *tax = OpenCopy(@"Examples/Microeconomics/03-tax-incidence-and-welfare.graphink", @"Tax Incidence and Welfare");
    GraphWindowController *owner = Window(tax, PressContent);
    Zoom(owner, @"Fit");
    Section(owner, 0);
    RSLine *demand = nil;  // the downward-sloping line
    for (RSLine *line in tax.editor.graph.userLineElements)
        if ((line.endPoint.y - line.startPoint.y) * (line.endPoint.x - line.startPoint.x) < 0) demand = line;
    Check(demand != nil, @"The demand line");
    Select(owner, demand);
    WriteWindow(owner, @"press-window-lesson");
    [tax close];

    // A lesson to start from: income and substitution effects, nothing selected.
    GraphDocument *effects = OpenCopy(@"Examples/Microeconomics/10-income-and-substitution-effects.graphink", @"Income and Substitution Effects");
    owner = Window(effects, PressContent);
    Zoom(owner, @"Fit");
    Section(owner, 2);
    WriteWindow(owner, @"press-window-example");
    [effects close];

    // A pasted table with its best-fit line, the points selected in the Data Points section.
    GraphDocument *scores = NewDocument(@"Test Scores");
    [scores.editor setCanvasSize:CGSizeMake(1080, 800)];  // the examples' page, so text keeps its usual size
    owner = Window(scores, PressContent);
    Paste(owner, Scores);
    Zoom(owner, @"Fit");
    RSGraph *graph = scores.editor.graph;
    Check(graph.userVertexElements.count == 11, @"Pasted 11 points");
    RSGroup *points = graph.userVertexElements;
    [graph changeLineTypeOf:points toConnectMethod:RSConnectLinearRegression];
    Clean(scores);  // no "Edited" under the title
    Section(owner, 3);
    Select(owner, points);
    WriteWindow(owner, @"press-window-paste");
    [scores close];

    // A chart built from official data.
    GraphDocument *data = OpenCopy(@"Examples/Data/house-prices-and-wages.graphink", @"House Prices and Wages in Real Terms, Spain");
    owner = Window(data, PressContent);
    Zoom(owner, @"Fit");
    Section(owner, 1);
    WriteWindow(owner, @"press-window-data");
    [data close];

    for (NSWindow *each in [NSApplication sharedApplication].windows) Check(!each.visible, [@"No window was shown: " stringByAppendingString:each.title]);
}

int main(int argc, const char *argv[]) {
    int status = 0;
    @autoreleasepool { @try {
        Check(argc >= 3, @"Usage: screenshots OUTPUT_DIR REPOSITORY_ROOT [--press]");
        Directory = @(argv[1]); Root = @(argv[2]);
        Written = [NSMutableArray array];
        [(Class)NSBundle.mainBundle.principalClass sharedApplication];
        [[FixtureDocumentController alloc] init];
        Check([NSBundle.mainBundle.bundleIdentifier hasPrefix:@"com.graphink.helpscreenshots."], @"Unique fixture domain required");
        PrivatePasteboard = [[NSPasteboard pasteboardWithUniqueName] retain];
        method_setImplementation(class_getClassMethod(NSPasteboard.class, @selector(generalPasteboard)), (IMP)PrivateGeneralPasteboard);
        Check([NSPasteboard generalPasteboard] == PrivatePasteboard, @"Paste reads the private pasteboard");
        NSError *error = nil;
        Check(RSRegisterStyleFonts(NSBundle.mainBundle, &error), [NSString stringWithFormat:@"The bundled fonts register as main.m does: %@", error]);
        Check(RSRegisterModernImages(NSBundle.mainBundle, &error), [NSString stringWithFormat:@"The toolbar and inspector artwork registers as main.m does: %@", error]);
        Check(RSRegisterModernCursors(NSBundle.mainBundle, &error), [NSString stringWithFormat:@"The tool cursors register as main.m does: %@", error]);
        [NSApplication sharedApplication].appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
        OFController *lifecycle = OFController.sharedController;
        Check([lifecycle isKindOfClass:NSClassFromString(@"AppController")], @"OFControllerClass is the production AppController");
        [lifecycle didInitialize]; [lifecycle startedRunning];
        [NSApplication sharedApplication].delegate = (id <NSApplicationDelegate>)lifecycle;
        if (argc >= 4 && strcmp(argv[3], "--press") == 0) CapturePress(); else CaptureAll();
        Check([lifecycle requestTermination] == OFControllerTerminateNow, @"Fixture lifecycle refused termination");
        [lifecycle willTerminate];
        [PrivatePasteboard releaseGlobally];
        printf("PASS help screenshots: %lu images, offscreen windows never shown\n", (unsigned long)Written.count);
    } @catch (NSException *exception) {
        NSLog(@"FAIL help screenshots: %@", exception); status = 1;
    } }
    return status;
}

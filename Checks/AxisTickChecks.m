// Automatic tick spacing on the production model (#57): an axis that grows or shrinks to new data
// chooses its ends with the tick spacing of the new range, not of the range it had before. Every case
// prints one tab-separated row on stdout and "CASE <id>" on stderr first, so check-axis-ticks.py can
// tie any assertion the model logs to its case. No app, window or document is used.
#import <Cocoa/Cocoa.h>
#import <OmniFoundation/OmniFoundation.h>
#import <GraphSketcherModel/RSAxis.h>
#import <GraphSketcherModel/RSDataImporter.h>
#import <GraphSketcherModel/RSDataMapper.h>
#import <GraphSketcherModel/RSGraph.h>
#import <GraphSketcherModel/RSGraphEditor.h>
#import <GraphSketcherModel/RSUndoer.h>
#import <GraphSketcherModel/RSUndoerOwner.h>

@interface AxisDocument : NSDocument <RSUndoerOwner>
@property(nonatomic, retain) RSGraphEditor *editor;
@end
@implementation AxisDocument
- (void)undoerPerformedChange:(RSUndoer *)undoer {}
- (void)dealloc { [_editor invalidate]; [_editor release]; [super dealloc]; }
@end

static int failures = 0;

static AxisDocument *Document(CGSize canvas) {
    AxisDocument *doc = [[[AxisDocument alloc] init] autorelease];
    [doc.undoManager disableUndoRegistration];
    RSUndoer *undoer = [[[RSUndoer alloc] initWithOwner:doc] autorelease];
    RSGraph *graph = [[[RSGraph alloc] initWithIdentifier:nil undoer:undoer] autorelease];
    [graph setupDefault];
    doc.editor = [[[RSGraphEditor alloc] initWithGraph:graph undoer:undoer] autorelease];
    [doc.editor setCanvasSize:canvas];
    return doc;
}

static NSString *TypeName(RSAxisType type) { return type == RSAxisTypeLogarithmic ? @"log" : @"linear"; }

// One row: what the axis ends at, its spacing and how many ticks it draws.
static void Row(NSString *identifier, NSString *how, RSAxis *axis, NSString *from, NSString *data, CGSize canvas) {
    data_p range = axis.max - axis.min;
    NSUInteger ticks = [[axis allTicks] count];
    BOOL within = ticks <= RSMaximumNumberOfTicks && (axis.axisType != RSAxisTypeLinear || range/axis.spacing <= RSMaximumNumberOfTicks);
    if (!within) failures++;
    printf("ROW\t%s\t%s\t%s\t%s\t%s\t%gx%g\t%.13g\t%.13g\t%.13g\t%lu\t%s\n", identifier.UTF8String, how.UTF8String,
           TypeName(axis.axisType).UTF8String, from.UTF8String, data.UTF8String, canvas.width, canvas.height,
           axis.min, axis.max, axis.spacing, (unsigned long)ticks, within ? "ok" : "TOO-MANY-TICKS");
}

static RSAxis *Axis(AxisDocument *doc, RSAxisType type, data_p min, data_p max, data_p userSpacing) {
    RSAxis *axis = doc.editor.graph.yAxis;
    [axis setMin:min andMax:max];
    if (type != axis.axisType) [axis setAxisType:type];
    [axis setMin:min andMax:max];
    if (userSpacing) [axis setUserSpacing:userSpacing];
    return axis;
}

static void Start(NSString *identifier) { fprintf(stderr, "CASE %s\n", identifier.UTF8String); }

// The axis is at [min0, max0] and is scaled to fit data spanning [lo, hi].
static void Fit(NSString *identifier, RSAxisType type, data_p min0, data_p max0, data_p lo, data_p hi, data_p userSpacing) {
    Start(identifier);
    CGSize canvas = CGSizeMake(500, 400);
    AxisDocument *doc = Document(canvas);
    RSAxis *axis = Axis(doc, type, min0, max0, userSpacing);
    [axis setRangeAsClosestTickMarksToMin:lo andMax:hi];
    Row(identifier, userSpacing ? [NSString stringWithFormat:@"fit, user spacing %g", userSpacing] : @"fit", axis,
        [NSString stringWithFormat:@"%g..%g", min0, max0], [NSString stringWithFormat:@"%g..%g", lo, hi], canvas);
}

// The axis is at [min0, max0] and grows to show one value (a single pasted or dragged point).
static void Expand(NSString *identifier, RSAxisType type, data_p min0, data_p max0, data_p value) {
    Start(identifier);
    CGSize canvas = CGSizeMake(500, 400);
    AxisDocument *doc = Document(canvas);
    RSAxis *axis = Axis(doc, type, min0, max0, 0);
    [axis expandRangeToIncludeValue:value];
    Row(identifier, @"expand", axis, [NSString stringWithFormat:@"%g..%g", min0, max0], [NSString stringWithFormat:@"%g", value], canvas);
}

// Edit ▸ Paste of a text table on a new graph, through the importer and the scaling the app does after it.
static void Paste(NSString *identifier, NSString *table, CGSize canvas, RSAxisType type) {
    Start(identifier);
    AxisDocument *doc = Document(canvas);
    RSGraph *graph = doc.editor.graph;
    if (type != RSAxisTypeLinear) { [graph.yAxis setMin:1 andMax:10]; [graph.yAxis setAxisType:type]; }
    NSString *from = [NSString stringWithFormat:@"%g..%g", graph.yAxis.min, graph.yAxis.max];
    RSGraphElement *imported = [[RSDataImporter sharedDataImporter] graphElementsFromString:table forGraph:graph connectSeries:NO];
    if (!imported) { printf("FAIL %s: nothing imported\n", identifier.UTF8String); failures++; return; }
    [graph addElement:imported];
    [doc.editor.mapper scaleAxesForNewObjects:[imported elements] importingData:YES];
    [RSDataImporter finishInterpretingStringDataForGraph:graph];
    NSString *ys = [[[table componentsSeparatedByString:@"\n"] valueForKey:@"description"] componentsJoinedByString:@" "];
    Row(identifier, @"paste", graph.yAxis, from, [ys stringByReplacingOccurrencesOfString:@"\t" withString:@","], canvas);
}

// calculateAutoSpacingForMin:max: must answer for the range it is given, whatever range the axis has now.
static void Independent(NSString *identifier, data_p min0, data_p max0, data_p lo, data_p hi) {
    Start(identifier);
    AxisDocument *a = Document(CGSizeMake(500, 400)), *b = Document(CGSizeMake(500, 400));
    data_p spacing = [Axis(a, RSAxisTypeLinear, min0, max0, 0) calculateAutoSpacingForMin:lo max:hi];
    data_p fresh = [Axis(b, RSAxisTypeLinear, lo, hi, 0) calculateAutoSpacingForMin:lo max:hi];
    BOOL ok = spacing == fresh && (hi - lo)/spacing <= RSMaximumNumberOfTicks;
    if (!ok) failures++;
    printf("SPACING\t%s\t%g..%g\t%g..%g\t%.13g\t%.13g\t%s\n", identifier.UTF8String, min0, max0, lo, hi, spacing, fresh, ok ? "ok" : "DEPENDS-ON-CURRENT-RANGE");
}

int main(void) { @autoreleasepool {
    OFController *controller = OFController.sharedController;
    [controller didInitialize]; [controller startedRunning];

    // The paste #55's check found: a column from 12 to 1234 on a new graph (0..10), at several canvas sizes.
    Paste(@"paste-12-1234", @"1\t12\n2\t1234\n", CGSizeMake(500, 400), RSAxisTypeLinear);
    Paste(@"paste-12-1234-small", @"1\t12\n2\t1234\n", CGSizeMake(150, 120), RSAxisTypeLinear);
    Paste(@"paste-12-1234-large", @"1\t12\n2\t1234\n", CGSizeMake(2000, 1600), RSAxisTypeLinear);
    Paste(@"paste-12-1234-log", @"1\t12\n2\t1234\n", CGSizeMake(500, 400), RSAxisTypeLogarithmic);
    Paste(@"paste-12-123", @"1\t12\n2\t123\n", CGSizeMake(500, 400), RSAxisTypeLinear);
    Paste(@"paste-1-9", @"1\t1\n2\t9\n", CGSizeMake(500, 400), RSAxisTypeLinear);
    Paste(@"paste-120-1234", @"1\t120\n2\t1234\n", CGSizeMake(500, 400), RSAxisTypeLinear);
    Paste(@"paste-0.01-0.5", @"1\t0.01\n2\t0.5\n", CGSizeMake(500, 400), RSAxisTypeLinear);

    // Growing: the new range is one to four orders of magnitude wider than the current one.
    Fit(@"grow-10-1234", RSAxisTypeLinear, 0, 10, 12, 1234, 0);
    Fit(@"grow-10-600", RSAxisTypeLinear, 0, 10, 12, 600, 0);
    Fit(@"grow-10-12345", RSAxisTypeLinear, 0, 10, 12, 12345, 0);
    Fit(@"grow-1-1234", RSAxisTypeLinear, 0, 1, 0.5, 1234, 0);
    Fit(@"grow-100-123456", RSAxisTypeLinear, 0, 100, 12, 123456, 0);
    Fit(@"grow-neg-10-1234", RSAxisTypeLinear, -10, 0, -1234, -12, 0);
    Fit(@"grow-log-10-1234", RSAxisTypeLogarithmic, 1, 10, 12, 1234, 0);
    Fit(@"grow-log-10-50", RSAxisTypeLogarithmic, 1, 10, 12, 50, 0);
    Fit(@"grow-user-1", RSAxisTypeLinear, 0, 10, 12, 1234, 1);
    Fit(@"grow-user-100", RSAxisTypeLinear, 0, 10, 12, 1234, 100);
    // Shrinking: the new range is much narrower than the current one.
    Fit(@"shrink-1000-1.2", RSAxisTypeLinear, 0, 1000, 0.012, 1.2, 0);
    Fit(@"shrink-10000-123", RSAxisTypeLinear, 0, 10000, 12, 123, 0);
    Fit(@"shrink-100-3", RSAxisTypeLinear, 0, 100, 0.5, 3, 0);
    // Same order of magnitude: the cases the samples and Examples exercise.
    Fit(@"same-10-8", RSAxisTypeLinear, 0, 10, 1, 8, 0);
    Fit(@"same-100-87", RSAxisTypeLinear, 0, 100, 3, 87, 0);
    // One point outside the axis.
    Expand(@"expand-10-1234", RSAxisTypeLinear, 0, 10, 1234);
    Expand(@"expand-10-12345", RSAxisTypeLinear, 0, 10, 12345);
    Expand(@"expand-10-neg1234", RSAxisTypeLinear, 0, 10, -1234);
    Expand(@"expand-10-15", RSAxisTypeLinear, 0, 10, 15);

    Independent(@"spacing-10-1234", 0, 10, 0, 1234);
    Independent(@"spacing-10-12345", 0, 10, 0, 12345);
    Independent(@"spacing-1000-1.2", 0, 1000, 0, 1.2);
    Independent(@"spacing-10-8", 0, 10, 0, 8);
    Start(@"end");

    printf(failures ? "FAIL axis ticks: %d case(s)\n" : "COMPLETE axis tick checks\n", failures);
    [controller requestTermination]; [controller willTerminate];
    return failures ? 1 : 0;
} }

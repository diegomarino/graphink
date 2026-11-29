// Pasted data on the production importer (RSDataImporter, as Edit ▸ Paste uses it): number columns
// become points without labels, and only a text column labels points. Until this check, a column
// index kept in a BOOL became 1 on arm64, so every point of a pasted table was labelled with its own
// y value. Isolated preferences (the app's registered defaults), no app window, no pasteboard.
#import <Cocoa/Cocoa.h>
#import <OmniFoundation/OmniFoundation.h>
#import <GraphSketcherModel/RSDataImporter.h>
#import <GraphSketcherModel/RSGraph.h>
#import <GraphSketcherModel/RSGraphEditor.h>
#import <GraphSketcherModel/RSGroup.h>
#import <GraphSketcherModel/RSTextLabel.h>
#import <GraphSketcherModel/RSUndoer.h>
#import <GraphSketcherModel/RSUndoerOwner.h>
#import <GraphSketcherModel/RSVertex.h>

static void Check(BOOL value, NSString *reason) {
    if (!value) [NSException raise:@"DataImportFailure" format:@"%@", reason];
}
@interface ImportDocument : NSDocument <RSUndoerOwner>
@property(nonatomic, retain) RSGraphEditor *editor;
@end
@implementation ImportDocument
- (void)undoerPerformedChange:(RSUndoer *)undoer {}
- (void)dealloc { [_editor invalidate]; [_editor release]; [super dealloc]; }
@end
static ImportDocument *Document(void) {
    ImportDocument *doc = [[[ImportDocument alloc] init] autorelease];
    doc.undoManager.groupsByEvent = NO;
    [doc.undoManager disableUndoRegistration];  // importing needs no undo here
    RSUndoer *undoer = [[[RSUndoer alloc] initWithOwner:doc] autorelease];
    RSGraph *graph = [[[RSGraph alloc] initWithIdentifier:nil undoer:undoer] autorelease];
    [graph setupDefault];
    doc.editor = [[[RSGraphEditor alloc] initWithGraph:graph undoer:undoer] autorelease];
    return doc;
}
// Imports a table and returns the point labels in row order ("" for a point without one).
static NSArray *PointLabels(NSString *table, NSUInteger expectedPoints) {
    ImportDocument *doc = Document();
    RSGraph *graph = doc.editor.graph;
    RSGraphElement *imported = [[RSDataImporter sharedDataImporter] graphElementsFromString:table forGraph:graph connectSeries:NO];
    Check(imported != nil, [@"Imported: " stringByAppendingString:table]);
    NSArray *elements = [imported isKindOfClass:RSGroup.class] ? [(RSGroup *)imported elements] : @[imported];
    NSMutableArray *labels = [NSMutableArray array];
    NSMutableArray *queue = [NSMutableArray arrayWithArray:elements];
    while (queue.count) {
        RSGraphElement *element = queue.firstObject; [queue removeObjectAtIndex:0];
        if ([element isKindOfClass:RSGroup.class]) { [queue addObjectsFromArray:[(RSGroup *)element elements]]; continue; }
        if (![element isKindOfClass:RSVertex.class]) continue;
        [labels addObject:element.label.text ?: @""];
    }
    Check(labels.count == expectedPoints, [NSString stringWithFormat:@"%lu points from %@, expected %lu", (unsigned long)labels.count, table, (unsigned long)expectedPoints]);
    return labels;
}

int main(void) { @autoreleasepool { @try {
    OFController *controller = OFController.sharedController;
    [controller didInitialize]; [controller startedRunning];
    Check([[OFPreferenceWrapper sharedPreferenceWrapper] boolForKey:@"ImportTextColumnAsPointLabels"], @"The app's default: a text column labels points");
    NSArray *none3 = @[@"", @"", @""];
    Check([PointLabels(@"1\t52\n2\t55\n3\t61\n", 3) isEqual:none3], @"Two number columns: no point labels");
    Check([PointLabels(@"Hours studied\tTest score\n1\t52\n2\t55\n3\t61\n", 3) isEqual:none3], @"Two number columns with headers: no point labels");
    Check([PointLabels(@"1,52\n2,55\n3,61\n", 3) isEqual:none3], @"Comma-separated: no point labels");
    NSArray *bars = PointLabels(@"year\tmedian\thigh\tlow\n1940\t52.4\t59.8\t43.2\n1941\t62.6\t66.2\t49.6\n", 6);
    Check([bars isEqual:(@[@"", @"", @"", @"", @"", @""])], [NSString stringWithFormat:@"Three y columns: no point labels, found %@", bars]);
    NSArray *named = PointLabels(@"Name\tx\ty\nAnna\t1\t2\nBen\t3\t4\n", 2);
    Check([named isEqual:(@[@"Anna", @"Ben"])], [NSString stringWithFormat:@"A text column with two number columns labels the points, found %@", named]);
    puts("PASS data import: number columns make unlabelled points (one, three y columns, tabs and commas); a text column labels them");
    Check([controller requestTermination] == OFControllerTerminateNow, @"Fixture termination"); [controller willTerminate];
} @catch (NSException *exception) { printf("FAIL %s\n", exception.reason.UTF8String); return 1; } }
    return 0;
}

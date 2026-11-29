// Pasted numbers on the production importer (RSDataImporter, as Edit ▸ Paste uses it) under the locale
// check-paste-numbers.py names on the command line (-AppleLocale es_ES or en_US; the Mac's own settings
// are never read or changed). "12.5" and "12,5" are both decimals on either Mac; "." or "," groups
// thousands only before groups of exactly three digits; a number whose form doesn't decide ("1.234")
// follows the rest of its column, else the Mac; when that reads it differently from the Mac, or the
// column mixes "12.5" and "12,5", the paste says so in the window's status bar (#55).
//
//   checks OUTPUT LOCALE DECIMAL        the checks, and OUTPUT/corpus.json
//   checks OUTPUT LOCALE DECIMAL corpus  only OUTPUT/corpus.json: what the importer makes of numbers and
//                                        tables written the Mac's way, to compare with another build
// Built with -DPASTE_MODEL_ONLY it links only GraphSketcherModel (any revision's, for the corpus);
// otherwise it also links the app's objects and pastes through a real RSGraphView with no window, from
// a private pasteboard. No application delegate, launch loop or general pasteboard.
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
#ifndef PASTE_MODEL_ONLY
#import "GraphDocument.h"
#import "RSGraphView.h"
#endif

static void Check(BOOL value, NSString *reason) {
    if (!value) [NSException raise:@"PasteNumberFailure" format:@"%@", reason];
}

@interface ImportDocument : NSDocument <RSUndoerOwner>
@property(nonatomic, retain) RSGraphEditor *editor;
@end
@implementation ImportDocument
- (void)undoerPerformedChange:(RSUndoer *)undoer {}
- (void)dealloc { [_editor invalidate]; [_editor release]; [super dealloc]; }
@end

static NSString *NoteOfLastImport(void) {
    RSDataImporter *importer = [RSDataImporter sharedDataImporter];
    return [importer respondsToSelector:@selector(numberFormatNote)] ? [importer performSelector:@selector(numberFormatNote)] : nil;
}

// Imports a table into a new graph and returns its points as @[x, y] in series order, or the text
// of the label it made instead.
static id Import(NSString *table) {
    ImportDocument *doc = [[[ImportDocument alloc] init] autorelease];
    doc.undoManager.groupsByEvent = NO;
    [doc.undoManager disableUndoRegistration];
    RSUndoer *undoer = [[[RSUndoer alloc] initWithOwner:doc] autorelease];
    RSGraph *graph = [[[RSGraph alloc] initWithIdentifier:nil undoer:undoer] autorelease];
    [graph setupDefault];
    doc.editor = [[[RSGraphEditor alloc] initWithGraph:graph undoer:undoer] autorelease];
    RSGraphElement *imported = [[RSDataImporter sharedDataImporter] graphElementsFromString:table forGraph:graph connectSeries:NO];
    [RSDataImporter finishInterpretingStringDataForGraph:graph];
    if (!imported)
        return [NSNull null];
    NSMutableArray *points = [NSMutableArray array], *labels = [NSMutableArray array];
    NSMutableArray *queue = [NSMutableArray arrayWithObject:imported];
    while (queue.count) {
        RSGraphElement *element = queue.firstObject; [queue removeObjectAtIndex:0];
        if ([element isKindOfClass:RSGroup.class]) { [queue addObjectsFromArray:[(RSGroup *)element elements]]; continue; }
        if ([element isKindOfClass:RSVertex.class]) [points addObject:@[@(((RSVertex *)element).position.x), @(((RSVertex *)element).position.y)]];
        else if ([element isKindOfClass:RSTextLabel.class]) [labels addObject:((RSTextLabel *)element).text ?: @""];
    }
    return points.count ? points : (id)@{@"labels": labels};
}

static NSArray *Ys(NSString *table) {
    id result = Import(table);
    Check([result isKindOfClass:NSArray.class], [NSString stringWithFormat:@"No points from %@: %@", table, result]);
    NSMutableArray *ys = [NSMutableArray array];
    for (NSArray *point in result) [ys addObject:point[1]];
    return ys;
}

static void ExpectYs(NSString *what, NSString *table, NSArray *expected, BOOL note) {
    NSArray *ys = Ys(table);
    Check([ys isEqual:expected], [NSString stringWithFormat:@"%@: %@ gave %@, expected %@", what, table, ys, expected]);
    NSString *said = NoteOfLastImport();
    Check(note ? said.length > 0 : said == nil, [NSString stringWithFormat:@"%@: note %@, expected %@", what, said, note ? @"one" : @"none"]);
    printf("PASS %s: %s\n", what.UTF8String, [[ys valueForKey:@"description"] componentsJoinedByString:@", "].UTF8String);
}

static void ExpectCell(NSString *cell, double expected) {
    double value = NAN;
    Check([RSDataImporter getDoubleValue:&value forString:cell] && value == expected, [NSString stringWithFormat:@"Cell %@ read as %g, expected %g", cell, value, expected]);
}

// Numbers and tables written the way this Mac writes them, which must import as they always have.
static NSDictionary *Corpus(BOOL decimalComma) {
    NSArray *cells = decimalComma
        ? @[@"12,5", @"-3,25", @"0,001", @"1234", @"1.234", @"1.234,5", @"1.234.567", @"1.234.567,89", @"(1.234,5)", @"€ 1.234,50", @"1.234,50 €", @"12,5 %", @"~12,5", @"1e3", @"1,5e3", @"12 345,6", @"1.23.4", @"abc", @"12,5,6", @"-", @"(12)", @""]
        : @[@"12.5", @"-3.25", @"0.001", @"1234", @"1,234", @"1,234.5", @"1,234,567", @"1,234,567.89", @"(1,234.5)", @"$1,234.50", @"1,234.50 $", @"12.5 %", @"~12.5", @"1e3", @"1.5e3", @"12 345.6", @"1,23,456", @"abc", @"12.5.6", @"-", @"(12)", @""];
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *cell in cells) {
        double value = 0;
        BOOL number = [RSDataImporter getDoubleValue:&value forString:cell];
        values[cell] = number ? @(value) : [NSNull null];
    }
    NSArray *tables = decimalComma
        ? @[@"12,5\n13,25\n-0,5\n", @"x\ty\n1\t12,5\n2\t1.234\n3\t1.234,5\n", @"a;b\n1;2,5\n3;4,75\n", @"Precio\n1.234\n5.678\n", @"Nombre\tx\ty\nAna\t1,5\t2\nBen\t3\t4,25\n", @"1\t(12,5)\n2\t-1.234,5\n", @"12,5\n", @"texto sin números\n"]
        : @[@"12.5\n13.25\n-0.5\n", @"x\ty\n1\t12.5\n2\t1,234\n3\t1,234.5\n", @"a,b\n1,2.5\n3,4.75\n", @"1,52\n2,55\n3,61\n", @"Price\n1.234\n5.678\n", @"Name\tx\ty\nAnn\t1.5\t2\nBen\t3\t4.25\n", @"1\t(12.5)\n2\t-1,234.5\n", @"12.5\n", @"text with no numbers\n"];
    NSMutableDictionary *imports = [NSMutableDictionary dictionary];
    for (NSString *table in tables) imports[table] = Import(table);
    return @{@"cells": values, @"tables": imports};
}

#ifndef PASTE_MODEL_ONLY
@interface FixtureGraphView : RSGraphView
- (void)useDocument:(GraphDocument *)document;
@end
@implementation FixtureGraphView
- (void)useDocument:(GraphDocument *)document { _document = document; }
@end
@interface StatusRecorder : NSObject
@property(nonatomic, copy) NSString *last;
@end
@implementation StatusRecorder
- (void)changed:(NSNotification *)note { self.last = note.object; }
- (void)dealloc { [_last release]; [super dealloc]; }
@end
static void Drain(void) {
    __block BOOL finished = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; });
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
    while (!finished && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
}
// Edit ▸ Paste of `text` into a new untitled document's graph view; returns the status bar's last message.
static NSString *PasteInApp(NSString *text, NSUInteger *points) {
    NSError *error = nil;
    GraphDocument *document = [[[GraphDocument alloc] initWithType:RSGraphFileType error:&error] autorelease];
    Check(document != nil && document.fileURL == nil, error.description ?: @"Untitled document");
    FixtureGraphView *view = [[[FixtureGraphView alloc] initWithFrame:NSMakeRect(0, 0, 520, 420)] autorelease];
    [view useDocument:document];
    document.graphView = view;
    [view setRSSelector:document.selectorObject];
    view.editor = document.editor;
    Check(view.window == nil, @"The fixture view has no window");
    StatusRecorder *recorder = [[[StatusRecorder alloc] init] autorelease];
    [NSNotificationCenter.defaultCenter addObserver:recorder selector:@selector(changed:) name:@"RSChangeToolbarMessage" object:nil];
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
    [pasteboard declareTypes:@[NSPasteboardTypeString] owner:nil];
    [pasteboard setString:text forType:NSPasteboardTypeString];
    [view pasteFromPasteboard:pasteboard replace:NO];
    Drain();
    [pasteboard releaseGlobally];
    [NSNotificationCenter.defaultCenter removeObserver:recorder];
    *points = [[document.graph userVertexElements] numberOfElementsWithClass:RSVertex.class];
    NSString *last = [[recorder.last copy] autorelease];
    document.graphView = nil;
    view.editor = nil;
    [view setRSSelector:nil];
    [document close];
    return last;
}
#endif

int main(int argc, const char *argv[]) { @autoreleasepool { @try {
    setvbuf(stdout, NULL, _IONBF, 0);  // keep PASS lines in order with the frameworks' stderr
    Check(argc >= 4, @"Usage: checks OUTPUT LOCALE DECIMAL [corpus]");
    NSString *output = @(argv[1]), *locale = @(argv[2]), *decimal = @(argv[3]);
    BOOL corpusOnly = argc > 4 && !strcmp(argv[4], "corpus");
#ifndef PASTE_MODEL_ONLY
    [NSApplication sharedApplication];
#endif
    OFController *controller = OFController.sharedController;
    [controller didInitialize]; [controller startedRunning];
    Check(NSApp.delegate == nil, @"Fixture must not install the application delegate");
    // The app has English text only, so a Spanish-region Mac gives it en_ES: the region, not the language, sets the separators.
    NSString *region = [locale componentsSeparatedByString:@"_"].lastObject;
    Check([[NSLocale.currentLocale objectForKey:NSLocaleCountryCode] isEqual:region], [NSString stringWithFormat:@"Locale %@, expected the region of %@", NSLocale.currentLocale.localeIdentifier, locale]);
    NSNumberFormatter *formatter = [[[NSNumberFormatter alloc] init] autorelease];
    formatter.numberStyle = NSNumberFormatterDecimalStyle;
    Check([formatter.decimalSeparator isEqual:decimal], [NSString stringWithFormat:@"Decimal separator %@ under %@, expected %@", formatter.decimalSeparator, locale, decimal]);
    BOOL comma = [decimal isEqual:@","];
    printf("PASS locale %s (%s): decimal separator \"%s\"\n", locale.UTF8String, NSLocale.currentLocale.localeIdentifier.UTF8String, decimal.UTF8String);

    NSData *json = [NSJSONSerialization dataWithJSONObject:Corpus(comma) options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:NULL];
    Check([json writeToFile:[output stringByAppendingPathComponent:@"corpus.json"] atomically:YES], @"Cannot write corpus.json");
    if (corpusOnly) {
        puts("PASS corpus written");
    } else {
        // Cells on their own (Edit ▸ Paste's column detection reads each one like this).
        for (NSString *cell in @[@"12.5", @"12,5"]) ExpectCell(cell, 12.5);
        ExpectCell(@"-0.25", -0.25); ExpectCell(@"-0,25", -0.25); ExpectCell(@".5", 0.5); ExpectCell(@"0.500", 0.5); ExpectCell(@"0,500", 0.5);
        ExpectCell(@"1.234.567", 1234567); ExpectCell(@"1,234,567", 1234567);
        ExpectCell(@"1.234,5", 1234.5); ExpectCell(@"1,234.5", 1234.5); ExpectCell(@"1234.567", 1234.567); ExpectCell(@"1234,567", 1234.567);
        ExpectCell(@"$1,234.50", 1234.5); ExpectCell(@"1.234,50 €", 1234.5); ExpectCell(@"12.5%", 12.5); ExpectCell(@"12,5 %", 12.5);
        ExpectCell(@"(12.5)", -12.5); ExpectCell(@"(12,5)", -12.5); ExpectCell(@"($1,234.50)", -1234.5); ExpectCell(@"(1.234,50 €)", -1234.5);
        ExpectCell(@"1.234", comma ? 1234 : 1.234); ExpectCell(@"1,234", comma ? 1.234 : 1234);  // undecided: the Mac's way, as before
        puts("PASS cells: decimals with \".\" and \",\", thousands with either, both at once, currency, percent, negatives in parentheses");

        ExpectYs(@"plain decimals with \".\", one column", @"12.5\n13.25\n-0.5\n", @[@12.5, @13.25, @-0.5], NO);
        ExpectYs(@"plain decimals with \",\", tabs", @"1\t12,5\n2\t13,25\n3\t-0,5\n", @[@12.5, @13.25, @-0.5], NO);
        ExpectYs(@"thousands with \".\"", @"1\t1.234.567\n2\t2.345.678\n", @[@1234567, @2345678], NO);
        ExpectYs(@"thousands with \",\"", @"1\t1,234,567\n2\t2,345,678\n", @[@1234567, @2345678], NO);
        ExpectYs(@"currency and percent", @"1\t$1,234.50\n2\t€1.234,50\n3\t12,5 %\n4\t12.5%\n", @[@1234.5, @1234.5, @12.5, @12.5], NO);
        ExpectYs(@"negatives in parentheses", @"1\t(12.5)\n2\t($1,234.50)\n3\t(1.234,5 €)\n", @[@-12.5, @-1234.5, @-1234.5], NO);
        // "1.234" next to "12,5": the column writes decimals with ",", so it's 1234. That is how a decimal-comma
        // Mac reads it anyway (nothing to say there); a decimal-point Mac would have read 1.234, so it says so.
        ExpectYs(@"\"1.234\" next to \"12,5\"", @"Price\tn\n1.234\t1\n12,5\t2\n", @[@1, @2], !comma);
        NSMutableArray *xs = [NSMutableArray array];
        for (NSArray *point in Import(@"Price\tn\n1.234\t1\n12,5\t2\n")) [xs addObject:point[0]];
        Check([xs isEqual:(@[@1234, @12.5])], [NSString stringWithFormat:@"\"1.234\" next to \"12,5\": %@", xs]);
        NSString *note = NoteOfLastImport();
        Check(comma ? note == nil : [note containsString:@"In Price, “1.234” was read with “.” separating thousands, because the column writes decimals with “,”."], [NSString stringWithFormat:@"Note under %@: %@", locale, note]);
        printf("PASS \"1.234\" next to \"12,5\": 1234 and 12.5; note: %s\n", note ? note.UTF8String : "none (the Mac reads it so)");
        ExpectYs(@"\"1,234\" next to \"12.5\"", @"1\t1,234\n2\t12.5\n", @[@1234, @12.5], comma);
        Check(comma ? [NoteOfLastImport() isEqual:@"In column 2, “1,234” was read with “,” separating thousands, because the column writes decimals with “.”."] : NoteOfLastImport() == nil, [NSString stringWithFormat:@"Note under %@: %@", locale, NoteOfLastImport()]);
        // Undecided numbers alone: the Mac's way, as before, and nothing to say.
        ExpectYs(@"undecided numbers only", @"1\t1.234\n2\t5.678\n", comma ? @[@1234, @5678] : @[@1.234, @5.678], NO);
        // A column that can't be decided: "12.5" and "12,5" are both there, so "1.234" is read the Mac's way and the paste says so.
        ExpectYs(@"the ambiguous mixed column", @"1\t1.234\n2\t12,5\n3\t12.5\n", @[comma ? @1234 : @1.234, @12.5, @12.5], YES);
        note = NoteOfLastImport();
        Check([note containsString:@"In column 2, which mixes"] && [note containsString:@"as your Mac writes numbers. Check those values."], [NSString stringWithFormat:@"Mixed note: %@", note]);
        printf("PASS the ambiguous mixed column: %s\n", note.UTF8String);

        // #46's paste fixtures (Checks/DataImportChecks.m on that branch): the same points and labels.
        Check([Import(@"1\t52\n2\t55\n3\t61\n") count] == 3, @"Two number columns");
        Check([Import(@"Hours studied\tTest score\n1\t52\n2\t55\n3\t61\n") count] == 3, @"Two number columns with headers");
        Check([Import(@"1,52\n2,55\n3,61\n") count] == 3, @"Comma-separated");
        Check([Ys(@"year\tmedian\thigh\tlow\n1940\t52.4\t59.8\t43.2\n1941\t62.6\t66.2\t49.6\n") isEqual:(@[@52.4, @62.6, @59.8, @66.2, @43.2, @49.6])], @"Three y columns, decimals with \".\"");
        Check([Import(@"Name\tx\ty\nAnna\t1\t2\nBen\t3\t4\n") isEqual:(@[@[@1, @2], @[@3, @4]])], @"A text column with two number columns");
        puts("PASS #46's paste tables: same points (one and three y columns, tabs and commas, a text column)");

#ifndef PASTE_MODEL_ONLY
        NSUInteger points = 0;
        // (Values of one magnitude: a windowless paste spanning 12 to 1234 trips RSAxis.m's tick-count assertion
        // with or without separators, before and after #55.)
        NSString *status = PasteInApp(@"Price\tn\n1.234\t1\n1500,5\t2\n", &points);
        Check(points == 2, [NSString stringWithFormat:@"Edit ▸ Paste made %lu points", (unsigned long)points]);
        if (comma) {
            Check(![status containsString:@"was read"], [NSString stringWithFormat:@"Status after a paste in the Mac's format: %@", status]);
        } else {
            Check([status containsString:@"In Price, “1.234” was read with “.” separating thousands"], [NSString stringWithFormat:@"Status after Edit ▸ Paste: %@", status]);
        }
        status = PasteInApp(comma ? @"1\t1.234\n2\t1000,5\n3\t1000.5\n" : @"1\t1.234\n2\t1,5\n3\t1.5\n", &points);  // "1.234" is 1234 or 1.234
        Check(points == 3 && [status containsString:@"which mixes"], [NSString stringWithFormat:@"Status after pasting a mixed column: %@ (%lu points)", status, (unsigned long)points]);
        printf("PASS Edit ▸ Paste: the status bar says %s\n", status.UTF8String);
#endif
        printf("PASS paste numbers under %s\n", locale.UTF8String);
    }
    Check([controller requestTermination] == OFControllerTerminateNow, @"Fixture termination"); [controller willTerminate];
} @catch (NSException *exception) { printf("FAIL %s\n", exception.reason.UTF8String); return 1; } }
    return 0;
}

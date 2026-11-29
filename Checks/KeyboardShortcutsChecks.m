// Help ▸ Keyboard Shortcuts (RSKeyboardShortcuts), on the production code and the built MainMenu.nib.
// Run by Checks/check-keyboard-shortcuts.py in two modes:
// - windowless: the main menu loaded from the app's MainMenu.nib; the window's menu rows equal an
//   independent walk of that menu (every visible item with a key equivalent, no missing, no extra, same
//   glyphs); known shortcuts read as the menus show them; the canvas keys are listed; the search
//   filter; the rows are written to EVIDENCE/rows.json for the driver to compare with MainMenu.xib and
//   the help book. No window is created.
// - windows: the shared window controller and its window, loaded and never shown: one instance, the
//   table shows every row with group rows for headings, search filters and shows an empty state,
//   VoiceOver labels, Escape closes, system colors in light and dark (snapshots as evidence).
#import "AppController.h"
#import "RSKeyboardShortcuts.h"
#import <OmniFoundation/OFController.h>
#import <objc/runtime.h>

static NSString *Directory;
static void Check(BOOL condition, NSString *message) {
    if (!condition) [NSException raise:@"KeyboardShortcutsCheckFailure" format:@"%@", message];
}
static void Drain(void) {
    for (int turn = 0; turn < 3; turn++) {
        __block BOOL finished = NO;
        dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; });
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
        while (!finished && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:deadline];
    }
}

static NSMenu *LoadMainMenu(void) {
    NSNib *nib = [[[NSNib alloc] initWithNibNamed:@"MainMenu" bundle:NSBundle.mainBundle] autorelease];
    NSArray *objects = nil;
    Check(nib && [nib instantiateWithOwner:[NSApplication sharedApplication] topLevelObjects:&objects], @"The built MainMenu.nib loads");
    NSMenu *main = nil;
    for (id object in objects)
        if ([object isKindOfClass:NSMenu.class] && [[object title] isEqualToString:@"MainMenu"]) main = object;
    Check(main != nil, @"MainMenu.nib has the main menu");
    [[objects retain] autorelease];
    [NSApplication sharedApplication].mainMenu = main;
    return main;
}

// The expected rows, walked separately from RSMenuShortcutSections with the simplest possible glyph
// rule (the app's menus use only letters, digits and punctuation as keys; anything else fails here).
static void Expect(NSMenu *menu, NSString *section, NSString *prefix, NSMutableArray *rows) {
    for (NSMenuItem *item in menu.itemArray) {
        if (item.isSeparatorItem || item.isHidden || !item.title.length) continue;
        NSString *name = prefix ? [prefix stringByAppendingFormat:@" ▸ %@", item.title] : item.title;
        NSString *key = item.keyEquivalent;
        if (key.length) {
            NSDictionary *special = @{@"\b": @"⌫", @"\x7f": @"⌫", @"\r": @"↩", @"\x1b": @"⎋", @"\t": @"⇥"};
            unichar first = [key characterAtIndex:0];
            Check(key.length == 1 && (special[key] || (first >= 0x21 && first < 0x7F)), [NSString stringWithFormat:@"%@ uses a key this check cannot spell: %@", name, key]);
            NSEventModifierFlags flags = item.keyEquivalentModifierMask;
            BOOL upper = ![key isEqualToString:key.lowercaseString];
            NSMutableString *glyphs = [NSMutableString string];
            if (flags & NSEventModifierFlagControl) [glyphs appendString:@"⌃"];
            if (flags & NSEventModifierFlagOption) [glyphs appendString:@"⌥"];
            if ((flags & NSEventModifierFlagShift) || upper) [glyphs appendString:@"⇧"];
            if (flags & NSEventModifierFlagCommand) [glyphs appendString:@"⌘"];
            [glyphs appendString:special[key] ?: key.uppercaseString];
            [rows addObject:@[section, name, glyphs]];
        }
        if (item.hasSubmenu) Expect(item.submenu, section, name, rows);
    }
}

static NSArray *Rows(NSArray<RSShortcutSection *> *sections) {
    NSMutableArray *rows = [NSMutableArray array];
    for (RSShortcutSection *section in sections)
        for (RSShortcut *shortcut in section.shortcuts) [rows addObject:@[section.title, shortcut.name, shortcut.keys]];
    return rows;
}
static NSString *KeysFor(NSArray *rows, NSString *section, NSString *name) {
    for (NSArray *row in rows) if ([row[0] isEqual:section] && [row[1] isEqual:name]) return row[2];
    return nil;
}

static void CheckWindowless(void) {
    NSMenu *main = LoadMainMenu();
    NSArray *sections = RSMenuShortcutSections(main);
    NSArray *rows = Rows(sections);
    NSMutableArray *expected = [NSMutableArray array];
    for (NSMenuItem *top in main.itemArray)
        if (top.hasSubmenu && !top.isHidden) Expect(top.submenu, top.title.length ? top.title : top.submenu.title, nil, expected);
    NSMutableArray *missing = [[expected mutableCopy] autorelease], *extra = [[rows mutableCopy] autorelease];
    [missing removeObjectsInArray:rows];
    [extra removeObjectsInArray:expected];
    Check(!missing.count && !extra.count && rows.count == expected.count, [NSString stringWithFormat:@"Window rows vs menu: missing %@, extra %@", missing, extra]);
    Check(rows.count >= 60, [NSString stringWithFormat:@"Only %lu menu shortcuts", (unsigned long)rows.count]);
    for (RSShortcutSection *section in sections) Check(section.fromMenu && section.shortcuts.count, @"Menu sections have rows");
    printf("PASS menu rows: %lu rows in %lu menus equal the main menu's key equivalents (no missing, no extra)\n", (unsigned long)rows.count, (unsigned long)sections.count);

    NSDictionary *known = @{@"File\tNew": @"⌘N", @"File\tSave As…": @"⇧⌘S", @"File\tExport ▸ PDF (Best for Print)": @"⌥⌘E",
                            @"Edit\tCopy Graph as Image": @"⌃⌥⌘C", @"Edit\tSelect All ▸ Fills": @"⌃⇧⌘A", @"Edit\tLine ▸ Best-Fit": @"⌃⌘K",
                            @"Edit\tLine ▸ None": @"⌥⇧⌘K", @"Edit\tFont ▸ Superscript": @"⌃⌘=", @"View\tTransparent Window": @"⇧⌘T",
                            @"View\tShow Grid": @"⌘'", @"Inspectors\tShow Inspector": @"⇧⌘I", @"Inspectors\tData": @"⌘4",
                            @"Window\tSelect Tool ▸ Fill": @"⌥⌘3", @"Help\tGraphink Help": @"⌘?"};
    for (NSString *key in known) {
        NSArray *parts = [key componentsSeparatedByString:@"\t"];
        Check([KeysFor(rows, parts[0], parts[1]) isEqual:known[key]], [NSString stringWithFormat:@"%@ ▸ %@ reads %@, expected %@", parts[0], parts[1], KeysFor(rows, parts[0], parts[1]), known[key]]);
    }
    Check([RSKeyEquivalentGlyphs(@"\r", NSEventModifierFlagOption) isEqual:@"⌥↩"] && [RSKeyEquivalentGlyphs(@"\x1b", 0) isEqual:@"⎋"] && [RSKeyEquivalentGlyphs(@"f", NSEventModifierFlagControl | NSEventModifierFlagCommand) isEqual:@"⌃⌘F"] && RSKeyEquivalentGlyphs(@"", NSEventModifierFlagCommand) == nil, @"Special keys and modifier order");
    printf("PASS glyphs: %lu known shortcuts read as the menus show them (⌃⌥⇧⌘ order, uppercase letter = Shift)\n", (unsigned long)known.count);

    NSArray *canvas = RSCanvasShortcutSections();
    NSArray *canvasRows = Rows(canvas);
    NSMutableSet *canvasKeys = [NSMutableSet set];
    for (NSArray *row in canvasRows) [canvasKeys addObject:row.lastObject];
    NSArray *required = @[@"D", @"F", @"⇧ or ⌘", @"↩", @"⎋", @"⌫", @"⌥↩", @"⇧-click", @"⌘-click", @"⌥-drag", @"← → ↑ ↓", @"⇧← ⇧→ ⇧↑ ⇧↓", @"⇥ ⇧⇥", @"Double-click", @"Double-click the line", @"Click"];
    for (NSString *key in required) Check([canvasKeys containsObject:key], [@"Canvas keys include " stringByAppendingString:key]);
    for (RSShortcutSection *section in canvas) Check(!section.fromMenu && [section.title hasPrefix:@"Canvas: "], @"Canvas sections are marked");
    for (RSShortcut *shortcut in [canvas valueForKeyPath:@"@unionOfArrays.shortcuts"]) Check(shortcut.spokenKeys.length && shortcut.name.length && shortcut.handlers.count, @"Canvas rows have names, spoken keys and the handlers they come from");
    printf("PASS canvas keys: %lu rows in %lu groups, with the tool keys, drawing, selecting, nudging and label editing keys\n", (unsigned long)canvasRows.count, (unsigned long)canvas.count);

    NSArray *all = [sections arrayByAddingObjectsFromArray:canvas];
    NSArray *found = Rows(RSFilterShortcutSections(all, @"transparent"));
    Check(found.count == 1 && [found[0] isEqual:(@[@"View", @"Transparent Window", @"⇧⌘T"])], [NSString stringWithFormat:@"Search transparent: %@", found]);
    found = Rows(RSFilterShortcutSections(all, @"shift command t"));
    Check([found containsObject:(@[@"View", @"Transparent Window", @"⇧⌘T"])], @"Search by spoken keys");
    found = Rows(RSFilterShortcutSections(all, @"⌃⌘k"));
    Check(found.count == 1 && [found[0][1] isEqual:@"Line ▸ Best-Fit"], [NSString stringWithFormat:@"Search by glyphs: %@", found]);
    Check(Rows(RSFilterShortcutSections(all, @"zzzz")).count == 0 && Rows(RSFilterShortcutSections(all, @"  ")).count == rows.count + canvasRows.count, @"No match, and an empty query shows everything");
    Check(Rows(RSFilterShortcutSections(all, @"LABEL edit")).count >= 2, @"Case-insensitive, every word");
    puts("PASS search: by name, section, glyphs or spoken keys, every word, case-insensitive; empty query shows all");

    NSMutableArray *menuJSON = [NSMutableArray array], *canvasJSON = [NSMutableArray array];
    for (NSArray *row in rows) [menuJSON addObject:@{@"section": row[0], @"name": row[1], @"keys": row[2]}];
    for (RSShortcutSection *section in canvas)
        for (RSShortcut *shortcut in section.shortcuts) [canvasJSON addObject:@{@"section": section.title, @"name": shortcut.name, @"keys": shortcut.keys, @"handlers": shortcut.handlers}];
    NSData *json = [NSJSONSerialization dataWithJSONObject:@{@"menu": menuJSON, @"canvas": canvasJSON} options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:NULL];
    Check([json writeToFile:[Directory stringByAppendingPathComponent:@"rows.json"] atomically:YES], @"rows.json written");

    Check([[NSApplication sharedApplication].delegate respondsToSelector:@selector(openKeyboardShortcuts:)] || [OFController.sharedController respondsToSelector:@selector(openKeyboardShortcuts:)], @"AppController handles Help ▸ Keyboard Shortcuts");
    NSMenuItem *help = nil;
    for (NSMenuItem *item in [[main itemWithTitle:@"Help"] submenu].itemArray) if (item.action == @selector(openKeyboardShortcuts:)) help = item;
    Check([help.title isEqualToString:@"Keyboard Shortcuts"], @"Help ▸ Keyboard Shortcuts sends openKeyboardShortcuts:");
    Check([NSBundle.mainBundle pathForResource:@"GraphSketcher Keyboard Shortcuts" ofType:@"pdf"] == nil, @"The 2014 PDF is not in the bundle");
    puts("PASS help menu: Help ▸ Keyboard Shortcuts sends openKeyboardShortcuts: to AppController; no PDF in the bundle");
}

static void Snapshot(NSWindow *window, NSString *name) {
    NSView *frame = window.contentView.superview;
    [window.contentView layoutSubtreeIfNeeded];
    [frame displayIfNeeded];
    NSBitmapImageRep *rep = [frame bitmapImageRepForCachingDisplayInRect:frame.bounds];
    [frame cacheDisplayInRect:frame.bounds toBitmapImageRep:rep];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[Directory stringByAppendingPathComponent:name] atomically:YES];
}

static void CheckWindows(void) {
    LoadMainMenu();
    RSKeyboardShortcutsWindowController *controller = [RSKeyboardShortcutsWindowController sharedController];
    Check(controller == [RSKeyboardShortcutsWindowController sharedController], @"One controller");
    NSWindow *window = controller.window;
    Check(window && !window.visible && window == [RSKeyboardShortcutsWindowController sharedController].window, @"One window, loaded and not shown");
    Check([window.title isEqualToString:@"Keyboard Shortcuts"] && (window.styleMask & NSWindowStyleMaskClosable) && (window.styleMask & NSWindowStyleMaskResizable) && !window.releasedWhenClosed, @"Titled, closable, resizable, kept when closed");
    Check(window.initialFirstResponder == controller.searchField, @"Typing goes to the search field first");
    [controller reloadShortcuts];
    [window.contentView layoutSubtreeIfNeeded];
    NSTableView *table = controller.tableView;
    NSArray *sections = controller.displayedSections;
    NSUInteger shortcuts = [[sections valueForKeyPath:@"@sum.shortcuts.@count"] unsignedIntegerValue];
    Check(table.numberOfRows == (NSInteger)(sections.count + shortcuts), [NSString stringWithFormat:@"%ld table rows for %lu headings and %lu shortcuts", (long)table.numberOfRows, (unsigned long)sections.count, (unsigned long)shortcuts]);
    NSUInteger headings = 0;
    for (NSInteger row = 0; row < table.numberOfRows; row++) {
        BOOL group = [table.delegate tableView:table isGroupRow:row];
        if (group) {
            NSTableCellView *cell = [table viewAtColumn:0 row:row makeIfNecessary:YES];
            Check(cell.textField.stringValue.length && [cell.accessibilityLabel isEqualToString:cell.textField.stringValue], @"Headings read their title");
            headings++;
            continue;
        }
        NSTableCellView *name = [table viewAtColumn:0 row:row makeIfNecessary:YES], *keys = [table viewAtColumn:1 row:row makeIfNecessary:YES];
        Check(name.textField.stringValue.length && keys.textField.stringValue.length, [NSString stringWithFormat:@"Row %ld shows a name and keys", (long)row]);
        Check(keys.textField.accessibilityLabel.length > 0 && name.textField.accessibilityLabel.length > 0, [NSString stringWithFormat:@"Row %ld has VoiceOver labels (keys in words)", (long)row]);
        Check([keys.textField.textColor isEqual:NSColor.labelColor] && [name.textField.textColor isEqual:NSColor.labelColor], @"Rows use the label color (light and dark)");
    }
    Check(headings == sections.count && headings >= 10, @"Every section has a heading row");
    Check([table.accessibilityLabel isEqualToString:@"Keyboard shortcuts"] && [controller.searchField.accessibilityLabel isEqualToString:@"Search shortcuts"], @"VoiceOver labels for the table and the search field");
    printf("PASS window: one instance, never shown; %ld rows (%lu headings, %lu shortcuts) with names, glyphs and spoken keys; VoiceOver labels\n", (long)table.numberOfRows, (unsigned long)headings, (unsigned long)shortcuts);

    controller.searchField.stringValue = @"grid";
    [controller.searchField sendAction:controller.searchField.action to:controller.searchField.target];
    Check(table.numberOfRows > 0 && controller.emptyLabel.hidden, @"Search grid finds rows");
    for (RSShortcutSection *section in controller.displayedSections)
        for (RSShortcut *shortcut in section.shortcuts)
            Check([[@[section.title, shortcut.name, shortcut.keys, shortcut.spokenKeys] componentsJoinedByString:@" "] localizedCaseInsensitiveContainsString:@"grid"], @"Every match contains the word");
    controller.searchField.stringValue = @"zzzz";
    [controller.searchField sendAction:controller.searchField.action to:controller.searchField.target];
    Check(table.numberOfRows == 0 && !controller.emptyLabel.hidden && [controller.emptyLabel.stringValue containsString:@"zzzz"], @"No match shows the empty state");
    Snapshot(window, @"empty-light.png");
    controller.searchField.stringValue = @"";
    [controller.searchField sendAction:controller.searchField.action to:controller.searchField.target];
    Check(table.numberOfRows == (NSInteger)(sections.count + shortcuts) && controller.emptyLabel.hidden, @"Clearing the search shows everything");
    puts("PASS search field: filters the table, shows an empty state, clears");

    for (NSAppearanceName name in @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]) {
        window.appearance = [NSAppearance appearanceNamed:name];
        Snapshot(window, [name isEqual:NSAppearanceNameAqua] ? @"window-light.png" : @"window-dark.png");
    }
    window.appearance = nil;
    puts("PASS appearances: light and dark drawn offscreen (system colors), snapshots in the evidence directory");

    // Count close requests (a closed window posts no second will-close notification), then restore.
    __block NSUInteger closes = 0;
    Method method = class_getInstanceMethod(window.class, @selector(performClose:));
    IMP original = method_setImplementation(method, imp_implementationWithBlock(^(id self, id sender) { closes++; }));
    [window cancelOperation:nil];
    NSEvent *escape = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:window.windowNumber context:nil characters:@"\x1b" charactersIgnoringModifiers:@"\x1b" isARepeat:NO keyCode:53];
    [window keyDown:escape];
    controller.searchField.stringValue = @"";
    Check([controller control:controller.searchField textView:[[[NSTextView alloc] init] autorelease] doCommandBySelector:@selector(cancelOperation:)], @"Escape in an empty search field is handled");
    method_setImplementation(method, original);
    Check(closes == 3, [NSString stringWithFormat:@"Escape asks the window to close from the window, the table and the empty search field (%lu requests)", (unsigned long)closes]);
    __block BOOL closed = NO;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:NSWindowWillCloseNotification object:window queue:nil usingBlock:^(NSNotification *note) { closed = YES; }];
    [window performClose:nil];
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    Check(closed, @"performClose: closes the window");
    controller.searchField.stringValue = @"x";
    Check(![controller control:controller.searchField textView:[[[NSTextView alloc] init] autorelease] doCommandBySelector:@selector(cancelOperation:)], @"Escape with text clears the search instead");
    controller.searchField.stringValue = @"";
    puts("PASS keyboard: Escape closes the window (from the table or an empty search field; ⌘W is File ▸ Close)");
    for (NSWindow *each in [NSApplication sharedApplication].windows) Check(!each.visible, [@"No window was shown: " stringByAppendingString:each.title]);
}

@interface RSKeyboardShortcutsWindowController (Checks) <NSSearchFieldDelegate>
- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command;
@end

int main(int argc, const char *argv[]) {
    int status = 0;
    @autoreleasepool { @try {
        Check(argc >= 3, @"Usage: checks EVIDENCE_DIR windowless|windows");
        Directory = @(argv[1]);
        BOOL windows = !strcmp(argv[2], "windows");
        [(Class)NSBundle.mainBundle.principalClass sharedApplication];
        Check([NSBundle.mainBundle.bundleIdentifier hasPrefix:@"com.graphink.keyboardshortcutschecks."], @"Unique fixture domain required");
        OFController *lifecycle = OFController.sharedController;
        Check([lifecycle isKindOfClass:NSClassFromString(@"AppController")], @"OFControllerClass is the production AppController");
        [lifecycle didInitialize]; [lifecycle startedRunning];
        if (windows) CheckWindows();
        else {
            CheckWindowless();
            Check([NSApplication sharedApplication].windows.count == 0, [NSString stringWithFormat:@"No window was created, found %@", [NSApplication sharedApplication].windows]);
        }
        Drain();
        Check([lifecycle requestTermination] == OFControllerTerminateNow, @"Fixture lifecycle refused termination");
        [lifecycle willTerminate];
        printf("PASS keyboard shortcuts checks (%s)\n", windows ? "offscreen window, never shown" : "windowless");
    } @catch (NSException *exception) {
        printf("FAIL keyboard shortcuts: %s\n", exception.reason.UTF8String); status = 1;
    } }
    return status;
}

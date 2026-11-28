// Help ▸ Keyboard Shortcuts. See RSKeyboardShortcuts.h. Built in code, not in a nib, and filled from
// [NSApplication sharedApplication].mainMenu each time it is shown.
#import "RSKeyboardShortcuts.h"

#pragma mark - Rows

@interface RSShortcut ()
- (id)initWithName:(NSString *)name keys:(NSString *)keys spokenKeys:(NSString *)spokenKeys;
@end
@implementation RSShortcut
@synthesize name = _name, keys = _keys, spokenKeys = _spokenKeys;
- (id)initWithName:(NSString *)name keys:(NSString *)keys spokenKeys:(NSString *)spokenKeys {
    if ((self = [super init])) {
        _name = [name copy]; _keys = [keys copy]; _spokenKeys = [spokenKeys copy];
    }
    return self;
}
- (void)dealloc { [_name release]; [_keys release]; [_spokenKeys release]; [super dealloc]; }
- (NSString *)description { return [NSString stringWithFormat:@"%@ = %@", _name, _keys]; }
@end

@interface RSShortcutSection ()
- (id)initWithTitle:(NSString *)title shortcuts:(NSArray *)shortcuts fromMenu:(BOOL)fromMenu;
@end
@implementation RSShortcutSection
@synthesize title = _title, shortcuts = _shortcuts, fromMenu = _fromMenu;
- (id)initWithTitle:(NSString *)title shortcuts:(NSArray *)shortcuts fromMenu:(BOOL)fromMenu {
    if ((self = [super init])) {
        _title = [title copy]; _shortcuts = [shortcuts copy]; _fromMenu = fromMenu;
    }
    return self;
}
- (void)dealloc { [_title release]; [_shortcuts release]; [super dealloc]; }
@end

#pragma mark - Glyphs

// A key as menus show it, and in words.
static NSString *KeyGlyph(unichar key, NSString **spoken) {
    struct { unichar key; NSString *glyph, *words; } named[] = {
        {'\r', @"↩", @"Return"}, {0x03, @"⌤", @"Enter"}, {'\t', @"⇥", @"Tab"}, {0x19, @"⇤", @"Back Tab"},
        {0x1B, @"⎋", @"Escape"}, {0x08, @"⌫", @"Delete"}, {0x7F, @"⌫", @"Delete"}, {' ', @"Space", @"Space"},
        {NSDeleteFunctionKey, @"⌦", @"Forward Delete"}, {NSLeftArrowFunctionKey, @"←", @"Left Arrow"},
        {NSRightArrowFunctionKey, @"→", @"Right Arrow"}, {NSUpArrowFunctionKey, @"↑", @"Up Arrow"},
        {NSDownArrowFunctionKey, @"↓", @"Down Arrow"}, {NSHomeFunctionKey, @"↖", @"Home"}, {NSEndFunctionKey, @"↘", @"End"},
        {NSPageUpFunctionKey, @"⇞", @"Page Up"}, {NSPageDownFunctionKey, @"⇟", @"Page Down"},
    };
    for (size_t index = 0; index < sizeof(named) / sizeof(named[0]); index++)
        if (named[index].key == key) { *spoken = named[index].words; return named[index].glyph; }
    if (key >= NSF1FunctionKey && key <= NSF35FunctionKey) {
        NSString *name = [NSString stringWithFormat:@"F%d", (int)(key - NSF1FunctionKey + 1)];
        *spoken = name;
        return name;
    }
    NSString *text = [[NSString stringWithCharacters:&key length:1] uppercaseString];
    *spoken = text;
    return text;
}

static NSString *Glyphs(NSString *keyEquivalent, NSEventModifierFlags modifiers, NSString **spokenOut) {
    if (keyEquivalent.length == 0) return nil;
    unichar key = [keyEquivalent characterAtIndex:0];
    if (key >= 'A' && key <= 'Z') modifiers |= NSEventModifierFlagShift;  // an uppercase letter means Shift
    NSMutableString *glyphs = [NSMutableString string];
    NSMutableArray *words = [NSMutableArray array];
    struct { NSEventModifierFlags flag; NSString *glyph, *word; } order[] = {
        {NSEventModifierFlagFunction, @"🌐", @"Function"}, {NSEventModifierFlagControl, @"⌃", @"Control"},
        {NSEventModifierFlagOption, @"⌥", @"Option"}, {NSEventModifierFlagShift, @"⇧", @"Shift"},
        {NSEventModifierFlagCommand, @"⌘", @"Command"},
    };
    for (size_t index = 0; index < sizeof(order) / sizeof(order[0]); index++) {
        if (modifiers & order[index].flag) {
            [glyphs appendString:order[index].glyph];
            [words addObject:order[index].word];
        }
    }
    NSString *spokenKey = nil;
    [glyphs appendString:KeyGlyph(key, &spokenKey)];
    [words addObject:spokenKey];
    if (spokenOut) *spokenOut = [words componentsJoinedByString:@" "];
    return glyphs;
}

NSString *RSKeyEquivalentGlyphs(NSString *keyEquivalent, NSEventModifierFlags modifiers) {
    return Glyphs(keyEquivalent, modifiers, NULL);
}

#pragma mark - Sections

static void CollectMenu(NSMenu *menu, NSString *prefix, NSMutableArray *shortcuts) {
    for (NSMenuItem *item in menu.itemArray) {
        if (item.isSeparatorItem || item.isHidden || item.title.length == 0) continue;
        NSString *name = prefix ? [NSString stringWithFormat:@"%@ ▸ %@", prefix, item.title] : item.title;
        NSString *spoken = nil;
        NSString *keys = Glyphs(item.keyEquivalent, item.keyEquivalentModifierMask, &spoken);
        if (keys)
            [shortcuts addObject:[[[RSShortcut alloc] initWithName:name keys:keys spokenKeys:spoken] autorelease]];
        if (item.hasSubmenu)
            CollectMenu(item.submenu, name, shortcuts);
    }
}

NSArray<RSShortcutSection *> *RSMenuShortcutSections(NSMenu *mainMenu) {
    NSMutableArray *sections = [NSMutableArray array];
    for (NSMenuItem *top in mainMenu.itemArray) {
        if (!top.hasSubmenu || top.isHidden) continue;
        NSMutableArray *shortcuts = [NSMutableArray array];
        CollectMenu(top.submenu, nil, shortcuts);
        if (!shortcuts.count) continue;
        NSString *title = top.title.length ? top.title : top.submenu.title;
        [sections addObject:[[[RSShortcutSection alloc] initWithTitle:title shortcuts:shortcuts fromMenu:YES] autorelease]];
    }
    return sections;
}

// The canvas keys, as RSMode, RSGraphView and the tools implement them (see the comments there).
NSArray<RSShortcutSection *> *RSCanvasShortcutSections(void) {
    NSArray *groups = @[
        @[NSLocalizedString(@"Canvas: Tools", @"Keyboard Shortcuts section"), @[
            // RSMode -handleKeyDown: / -handleKeyUp: (RS_HOTKEY_DRAW, RS_HOTKEY_FILL)
            @[NSLocalizedString(@"Draw tool, while the key is held", @"Keyboard Shortcuts row"), @"D", @"D"],
            @[NSLocalizedString(@"Fill tool, while the key is held", @"Keyboard Shortcuts row"), @"F", @"F"],
            @[NSLocalizedString(@"Add a label (any tool)", @"Keyboard Shortcuts row"), NSLocalizedString(@"Double-click", @"Keyboard Shortcuts keys"), NSLocalizedString(@"Double-click", @"Keyboard Shortcuts keys")],
        ]],
        @[NSLocalizedString(@"Canvas: Drawing Lines and Fills", @"Keyboard Shortcuts section"), @[
            // RSDrawTool / RSFillTool -mouseMoved: (+[RSTool shouldStraighten:]), -insertNewline:, -cancelOperation:, -delete:
            @[NSLocalizedString(@"Keep the next segment horizontal, vertical or at 45°", @"Keyboard Shortcuts row"), NSLocalizedString(@"⇧ or ⌘", @"Keyboard Shortcuts keys"), NSLocalizedString(@"Shift or Command", @"Keyboard Shortcuts keys")],
            @[NSLocalizedString(@"Finish the line or fill", @"Keyboard Shortcuts row"), @"↩", @"Return"],
            @[NSLocalizedString(@"Cancel the line or fill", @"Keyboard Shortcuts row"), @"⎋", @"Escape"],
            @[NSLocalizedString(@"Remove the last point placed", @"Keyboard Shortcuts row"), @"⌫", @"Delete"],
            @[NSLocalizedString(@"Fill: add all the points of a group (such as a pasted data set)", @"Keyboard Shortcuts row"), NSLocalizedString(@"⌘-click a point", @"Keyboard Shortcuts keys"), NSLocalizedString(@"Command click a point", @"Keyboard Shortcuts keys")],
        ]],
        @[NSLocalizedString(@"Canvas: Selecting and Moving", @"Keyboard Shortcuts section"), @[
            // RSModifyTool -mouseDown: / -mouseDragged: / -performRectangularSelect, RSGraphView -move…:, -delete:, -insertTab:
            @[NSLocalizedString(@"Add to the selection, with the points in between", @"Keyboard Shortcuts row"), NSLocalizedString(@"⇧-click", @"Keyboard Shortcuts keys"), NSLocalizedString(@"Shift click", @"Keyboard Shortcuts keys")],
            @[NSLocalizedString(@"Add or remove one object", @"Keyboard Shortcuts row"), NSLocalizedString(@"⌘-click", @"Keyboard Shortcuts keys"), NSLocalizedString(@"Command click", @"Keyboard Shortcuts keys")],
            @[NSLocalizedString(@"Select only what the rectangle encloses", @"Keyboard Shortcuts row"), NSLocalizedString(@"⌥-drag", @"Keyboard Shortcuts keys"), NSLocalizedString(@"Option drag", @"Keyboard Shortcuts keys")],
            @[NSLocalizedString(@"Duplicate the selection and move the copy", @"Keyboard Shortcuts row"), NSLocalizedString(@"⌥-drag", @"Keyboard Shortcuts keys"), NSLocalizedString(@"Option drag", @"Keyboard Shortcuts keys")],
            @[NSLocalizedString(@"Keep a dragged point level, vertical or at 45°", @"Keyboard Shortcuts row"), NSLocalizedString(@"⇧ or ⌘ while dragging", @"Keyboard Shortcuts keys"), NSLocalizedString(@"Shift or Command while dragging", @"Keyboard Shortcuts keys")],
            @[NSLocalizedString(@"Nudge the selection by 1 point", @"Keyboard Shortcuts row"), @"← → ↑ ↓", NSLocalizedString(@"Arrow keys", @"Keyboard Shortcuts keys")],
            @[NSLocalizedString(@"Move the selection by one tick", @"Keyboard Shortcuts row"), @"⇧← ⇧→ ⇧↑ ⇧↓", NSLocalizedString(@"Shift arrow keys", @"Keyboard Shortcuts keys")],
            @[NSLocalizedString(@"Delete the selection", @"Keyboard Shortcuts row"), @"⌫", @"Delete"],
            @[NSLocalizedString(@"Edit the selected label", @"Keyboard Shortcuts row"), @"↩", @"Return"],
            @[NSLocalizedString(@"Select the next or previous label", @"Keyboard Shortcuts row"), @"⇥ ⇧⇥", NSLocalizedString(@"Tab, Shift Tab", @"Keyboard Shortcuts keys")],
        ]],
        @[NSLocalizedString(@"Canvas: Editing a Label", @"Keyboard Shortcuts section"), @[
            // RSGraphView -textDidEndEditing: (NSTextMovement) and the field editor
            @[NSLocalizedString(@"Finish editing", @"Keyboard Shortcuts row"), @"↩", @"Return"],
            @[NSLocalizedString(@"Start a new line in the label", @"Keyboard Shortcuts row"), @"⌥↩", @"Option Return"],
            @[NSLocalizedString(@"Finish and edit the next or previous label", @"Keyboard Shortcuts row"), @"⇥ ⇧⇥", NSLocalizedString(@"Tab, Shift Tab", @"Keyboard Shortcuts keys")],
        ]],
    ];
    NSMutableArray *sections = [NSMutableArray array];
    for (NSArray *group in groups) {
        NSMutableArray *shortcuts = [NSMutableArray array];
        for (NSArray *row in group[1])
            [shortcuts addObject:[[[RSShortcut alloc] initWithName:row[0] keys:row[1] spokenKeys:row[2]] autorelease]];
        [sections addObject:[[[RSShortcutSection alloc] initWithTitle:group[0] shortcuts:shortcuts fromMenu:NO] autorelease]];
    }
    return sections;
}

NSArray<RSShortcutSection *> *RSFilterShortcutSections(NSArray<RSShortcutSection *> *sections, NSString *query) {
    NSArray *words = [[query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    words = [words filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
    if (!words.count) return sections;
    NSStringCompareOptions options = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch;
    NSMutableArray *result = [NSMutableArray array];
    for (RSShortcutSection *section in sections) {
        NSMutableArray *matches = [NSMutableArray array];
        for (RSShortcut *shortcut in section.shortcuts) {
            NSString *haystack = [@[section.title, shortcut.name, shortcut.keys, shortcut.spokenKeys] componentsJoinedByString:@"\n"];
            BOOL all = YES;
            for (NSString *word in words)
                if ([haystack rangeOfString:word options:options].location == NSNotFound) { all = NO; break; }
            if (all) [matches addObject:shortcut];
        }
        if (matches.count)
            [result addObject:[[[RSShortcutSection alloc] initWithTitle:section.title shortcuts:matches fromMenu:section.fromMenu] autorelease]];
    }
    return result;
}

#pragma mark - Window

// Escape closes the window from anywhere in it (the search field clears its text first).
@interface RSKeyboardShortcutsWindow : NSWindow
@end
@implementation RSKeyboardShortcutsWindow
- (void)cancelOperation:(id)sender { [self performClose:sender]; }
- (void)keyDown:(NSEvent *)event {
    if ([event.charactersIgnoringModifiers isEqualToString:@"\x1b"]) [self performClose:self];  // Escape in the table
    else [super keyDown:event];
}
@end

@interface RSKeyboardShortcutsWindowController () <NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate>
@end

@implementation RSKeyboardShortcutsWindowController
{
    NSSearchField *_searchField;
    NSTableView *_tableView;
    NSTextField *_emptyLabel;
    NSArray *_allSections, *_displayedSections;
    NSMutableArray *_rows;  // RSShortcutSection (a heading) or RSShortcut
}
@synthesize searchField = _searchField, tableView = _tableView, emptyLabel = _emptyLabel, displayedSections = _displayedSections;

+ (RSKeyboardShortcutsWindowController *)sharedController {
    static RSKeyboardShortcutsWindowController *shared = nil;
    if (!shared) shared = [[RSKeyboardShortcutsWindowController alloc] init];
    return shared;
}

- (id)init {
    NSWindow *window = [[[RSKeyboardShortcutsWindow alloc] initWithContentRect:NSMakeRect(0, 0, 520, 620)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
        backing:NSBackingStoreBuffered defer:YES] autorelease];
    if (!(self = [super initWithWindow:window])) return nil;
    window.title = NSLocalizedString(@"Keyboard Shortcuts", @"Keyboard Shortcuts window title");
    window.releasedWhenClosed = NO;
    window.contentMinSize = NSMakeSize(380, 300);
    window.tabbingMode = NSWindowTabbingModeDisallowed;
    _rows = [[NSMutableArray alloc] init];

    NSView *content = window.contentView;
    _searchField = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    _searchField.translatesAutoresizingMaskIntoConstraints = NO;
    _searchField.placeholderString = NSLocalizedString(@"Search shortcuts", @"Keyboard Shortcuts search placeholder");
    _searchField.accessibilityLabel = NSLocalizedString(@"Search shortcuts", @"Keyboard Shortcuts search accessibility label");
    _searchField.sendsSearchStringImmediately = YES;
    _searchField.target = self;
    _searchField.action = @selector(searchChanged:);
    _searchField.delegate = self;
    [content addSubview:_searchField];

    _tableView = [[NSTableView alloc] initWithFrame:NSZeroRect];
    NSTableColumn *name = [[[NSTableColumn alloc] initWithIdentifier:@"name"] autorelease];
    name.title = NSLocalizedString(@"Command", @"Keyboard Shortcuts column");
    name.resizingMask = NSTableColumnAutoresizingMask;
    NSTableColumn *keys = [[[NSTableColumn alloc] initWithIdentifier:@"keys"] autorelease];
    keys.title = NSLocalizedString(@"Keys", @"Keyboard Shortcuts column");
    keys.width = 150; keys.minWidth = 110;
    [_tableView addTableColumn:name];
    [_tableView addTableColumn:keys];
    _tableView.headerView = nil;
    _tableView.style = NSTableViewStyleInset;
    _tableView.columnAutoresizingStyle = NSTableViewFirstColumnOnlyAutoresizingStyle;
    _tableView.floatsGroupRows = YES;
    _tableView.rowSizeStyle = NSTableViewRowSizeStyleDefault;
    _tableView.usesAutomaticRowHeights = YES;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.accessibilityLabel = NSLocalizedString(@"Keyboard shortcuts", @"Keyboard Shortcuts table accessibility label");
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSZeroRect] autorelease];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.documentView = _tableView;
    scroll.hasVerticalScroller = YES;
    scroll.drawsBackground = NO;
    [content addSubview:scroll];

    _emptyLabel = [[NSTextField labelWithString:@""] retain];
    _emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _emptyLabel.textColor = NSColor.secondaryLabelColor;
    _emptyLabel.alignment = NSTextAlignmentCenter;
    _emptyLabel.hidden = YES;
    [content addSubview:_emptyLabel];

    [NSLayoutConstraint activateConstraints:@[
        [_searchField.topAnchor constraintEqualToAnchor:content.topAnchor constant:12],
        [_searchField.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:20],
        [_searchField.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-20],
        [scroll.topAnchor constraintEqualToAnchor:_searchField.bottomAnchor constant:8],
        [scroll.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
        [_emptyLabel.centerXAnchor constraintEqualToAnchor:scroll.centerXAnchor],
        [_emptyLabel.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:40],
        [_emptyLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:content.leadingAnchor constant:20],
        [_emptyLabel.trailingAnchor constraintLessThanOrEqualToAnchor:content.trailingAnchor constant:-20],
    ]];
    window.initialFirstResponder = _searchField;
    [window center];
    [self reloadShortcuts];
    return self;
}

- (void)dealloc {
    [_searchField release]; [_tableView release]; [_emptyLabel release];
    [_allSections release]; [_displayedSections release]; [_rows release];
    [super dealloc];
}

- (void)reloadShortcuts {
    NSMutableArray *sections = [NSMutableArray arrayWithArray:RSMenuShortcutSections([NSApplication sharedApplication].mainMenu)];
    [sections addObjectsFromArray:RSCanvasShortcutSections()];
    [_allSections release];
    _allSections = [sections copy];
    [self searchChanged:nil];
}

- (void)searchChanged:(id)sender {
    [_displayedSections release];
    _displayedSections = [RSFilterShortcutSections(_allSections, _searchField.stringValue) copy];
    [_rows removeAllObjects];
    for (RSShortcutSection *section in _displayedSections) {
        [_rows addObject:section];
        [_rows addObjectsFromArray:section.shortcuts];
    }
    [_tableView reloadData];
    _emptyLabel.hidden = _rows.count > 0;
    _emptyLabel.stringValue = [NSString stringWithFormat:NSLocalizedString(@"No shortcuts match “%@”.", @"Keyboard Shortcuts empty search"), _searchField.stringValue];
}

- (IBAction)showWindow:(id)sender {
    [self reloadShortcuts];  // the menus may have changed (titles, the user's own shortcuts)
    [super showWindow:sender];
}

// Escape in an empty search field closes the window; with text, it clears it as usual.
- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    if (command == @selector(cancelOperation:) && _searchField.stringValue.length == 0) {
        [self.window performClose:self];
        return YES;
    }
    return NO;
}

#pragma mark Table

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView { return (NSInteger)_rows.count; }
- (BOOL)tableView:(NSTableView *)tableView isGroupRow:(NSInteger)row { return [_rows[(NSUInteger)row] isKindOfClass:RSShortcutSection.class]; }
- (BOOL)tableView:(NSTableView *)tableView shouldSelectRow:(NSInteger)row { return ![self tableView:tableView isGroupRow:row]; }

static NSTextField *CellField(NSTableView *tableView, NSString *identifier) {
    NSTableCellView *cell = [tableView makeViewWithIdentifier:identifier owner:nil];
    if (cell) return cell.textField;
    return nil;
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    id item = _rows[(NSUInteger)row];
    BOOL heading = [item isKindOfClass:RSShortcutSection.class];
    NSString *identifier = heading ? @"heading" : column.identifier;
    NSTextField *field = CellField(tableView, identifier);
    NSTableCellView *cell = (NSTableCellView *)field.superview;
    if (!field) {
        cell = [[[NSTableCellView alloc] initWithFrame:NSZeroRect] autorelease];
        cell.identifier = identifier;
        field = [NSTextField labelWithString:@""];
        field.translatesAutoresizingMaskIntoConstraints = NO;
        field.lineBreakMode = NSLineBreakByTruncatingTail;
        if (heading) {
            field.font = [NSFont boldSystemFontOfSize:NSFont.smallSystemFontSize];
            field.textColor = NSColor.secondaryLabelColor;
        } else if ([identifier isEqualToString:@"keys"]) {
            field.alignment = NSTextAlignmentRight;
            field.textColor = NSColor.labelColor;
        }
        [field setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        [cell addSubview:field];
        cell.textField = field;
        [NSLayoutConstraint activateConstraints:@[
            [field.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:4],
            [field.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor constant:-4],
            [field.topAnchor constraintEqualToAnchor:cell.topAnchor constant:3],
            [field.bottomAnchor constraintEqualToAnchor:cell.bottomAnchor constant:-3],
        ]];
    }
    if (heading) {
        RSShortcutSection *section = item;
        field.stringValue = section.title;
        cell.accessibilityLabel = section.title;
    } else {
        RSShortcut *shortcut = item;
        BOOL keys = [identifier isEqualToString:@"keys"];
        field.stringValue = keys ? shortcut.keys : shortcut.name;
        // VoiceOver reads the keys in words; the name column reads as shown.
        field.accessibilityLabel = keys ? shortcut.spokenKeys : shortcut.name;
        cell.accessibilityLabel = keys ? shortcut.spokenKeys : shortcut.name;
    }
    return cell;
}

@end

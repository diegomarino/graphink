// Help ▸ Keyboard Shortcuts: a window that lists every key equivalent of the app's main menu, read
// from the live menu each time the window is shown (so it follows the menus, including the user's
// own shortcuts from System Settings), and the canvas keys that are not menu items.
#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// One row: what the keys do, the keys as menus show them ("⇧⌘T"), and the same keys in words for
// VoiceOver ("Shift Command T").
@interface RSShortcut : NSObject
@property(nonatomic, readonly, copy) NSString *name;
@property(nonatomic, readonly, copy) NSString *keys;
@property(nonatomic, readonly, copy) NSString *spokenKeys;
@property(nonatomic, readonly, copy, nullable) NSArray<NSString *> *handlers;  // canvas rows: the code that implements them, "Class -method:"
@end

// A group of rows under a heading: a top-level menu ("File") or a group of canvas keys.
@interface RSShortcutSection : NSObject
@property(nonatomic, readonly, copy) NSString *title;
@property(nonatomic, readonly, copy) NSArray<RSShortcut *> *shortcuts;
@property(nonatomic, readonly) BOOL fromMenu;
@end

// The keys of a menu item as menus show them: ⌃⌥⇧⌘ in that order, then the key. An uppercase letter
// implies Shift. Returns nil for an empty key equivalent.
NSString * _Nullable RSKeyEquivalentGlyphs(NSString *keyEquivalent, NSEventModifierFlags modifiers);

// Every visible item with a key equivalent, by top-level menu, in menu order. Items in submenus are
// named by their path ("Line ▸ Curved").
NSArray<RSShortcutSection *> *RSMenuShortcutSections(NSMenu *mainMenu);

// The canvas keys that are not menu items: tool keys, keys and modifiers while drawing, selecting and
// editing labels.
NSArray<RSShortcutSection *> *RSCanvasShortcutSections(void);

// Sections whose rows match every word of the query in their name, section title or keys (spoken or
// glyphs), case- and diacritic-insensitive; sections without matching rows are left out.
NSArray<RSShortcutSection *> *RSFilterShortcutSections(NSArray<RSShortcutSection *> *sections, NSString *query);

@interface RSKeyboardShortcutsWindowController : NSWindowController
+ (RSKeyboardShortcutsWindowController *)sharedController;  // one window for the app
- (void)reloadShortcuts;  // re-reads the main menu; -showWindow: calls it before bringing the window front
@property(nonatomic, readonly) NSSearchField *searchField;
@property(nonatomic, readonly) NSTableView *tableView;
@property(nonatomic, readonly) NSTextField *emptyLabel;
@property(nonatomic, readonly, copy) NSArray<RSShortcutSection *> *displayedSections;  // after the search filter
@end

NS_ASSUME_NONNULL_END

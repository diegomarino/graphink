#import <AppKit/AppKit.h>

// Toolbar and inspector icons need no registration: Images/Icons.xcassets ships each
// one under the name nibs and code request, with its template flag and point size.

// The draw and fill pointers use their own names, so no image resource is reassigned.
BOOL RSRegisterModernCursors(NSBundle *bundle, NSError **error);
NSCursor *RSGraphCursor(BOOL fill);

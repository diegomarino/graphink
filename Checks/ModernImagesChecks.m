#import <AppKit/AppKit.h>

// The toolbar and inspector icons of a built Graphink.app: Images/Icons.xcassets is the only
// source of these names, with no registration step. Usage: modern-images APP MEANINGS_JSON
// (UI/Design/Production/meanings.json gives each name's point size and template flag).

static void check(BOOL condition, NSString *message)
{
    if (!condition) {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

static NSData *render(NSImage *image, CGFloat scale)
{
    NSSize size = image.size;
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)(size.width * scale) pixelsHigh:(NSInteger)(size.height * scale) bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0] autorelease];
    rep.size = size;
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    [image drawInRect:NSMakeRect(0, 0, size.width, size.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
    [NSGraphicsContext restoreGraphicsState];
    return [NSData dataWithBytes:rep.bitmapData length:(NSUInteger)(rep.bytesPerRow * rep.pixelsHigh)];
}

static NSUInteger coveredPixels(NSData *rgba)
{
    const unsigned char *bytes = rgba.bytes;
    NSUInteger count = 0;
    for (NSUInteger i = 3; i < rgba.length; i += 4)
        count += bytes[i] != 0;
    return count;
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        check(argc == 3, @"Pass an app bundle path and UI/Design/Production/meanings.json");
        NSBundle *bundle = [NSBundle bundleWithPath:[NSString stringWithUTF8String:argv[1]]];
        check(bundle != nil, @"App bundle");
        NSDictionary *meanings = [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[2]]] options:0 error:NULL];
        check([meanings isKindOfClass:[NSDictionary class]] && meanings.count == 54, @"54 named icons in meanings.json");

        NSString *resources = bundle.resourcePath;
        check([[NSFileManager defaultManager] fileExistsAtPath:[resources stringByAppendingPathComponent:@"Assets.car"]], @"Compiled asset catalog in Resources");

        for (NSString *name in meanings) {
            NSDictionary *entry = meanings[name];
            // A loose file of the same name would shadow or duplicate the catalog image.
            check([bundle pathForImageResource:name] == nil, [NSString stringWithFormat:@"No loose image file named %@", name]);
            NSImage *image = [bundle imageForResource:name];
            check(image && image.isValid, [NSString stringWithFormat:@"%@ loads from the asset catalog", name]);
            check(image.isTemplate == [entry[@"template"] boolValue], [NSString stringWithFormat:@"%@ template state", name]);
            NSSize expected = NSMakeSize([entry[@"width"] doubleValue], [entry[@"height"] doubleValue]);
            check(NSEqualSizes(image.size, expected), [NSString stringWithFormat:@"%@ is %@, expected %@", name, NSStringFromSize(image.size), NSStringFromSize(expected)]);
            check(coveredPixels(render(image, 1)) > 0, [NSString stringWithFormat:@"%@ draws something", name]);
            // The catalog keeps the PDF as a resolution-independent representation (no fixed pixel size).
            BOOL vector = NO;
            for (NSImageRep *rep in image.representations)
                vector |= rep.pixelsWide == NSImageRepMatchesDevice && rep.pixelsHigh == NSImageRepMatchesDevice;
            check(vector, [NSString stringWithFormat:@"%@ keeps its vector representation", name]);
        }
        check(![render([bundle imageForResource:@"lockIcon"], 2) isEqualToData:render([bundle imageForResource:@"unlockIcon"], 2)], @"Lock and unlock remain distinct");
        check(![render([bundle imageForResource:@"groupIcon"], 2) isEqualToData:render([bundle imageForResource:@"ungroupIcon"], 2)], @"Group and ungroup remain distinct");

        // No legacy artwork of these names, nor the removed cursors and checkboxes, anywhere in Resources.
        NSMutableSet *removed = [NSMutableSet setWithArray:meanings.allKeys];
        [removed addObjectsFromArray:@[@"DrawCursor", @"FillCursor", @"MarkerCursor", @"MarkerCursor_old", @"PenCursor", @"arrow16", @"ibeam16", @"checkboxFancyDeselected", @"checkboxFancySelected"]];
        NSUInteger files = 0;
        for (NSString *path in [[NSFileManager defaultManager] enumeratorAtPath:resources]) {
            NSString *stem = path.lastPathComponent.stringByDeletingPathExtension;
            if ([stem hasSuffix:@"@2x"])
                stem = [stem substringToIndex:stem.length - 3];
            check(![removed containsObject:stem], [NSString stringWithFormat:@"Legacy resource still ships: %@", path]);
            files++;
        }
        NSLog(@"PASS: %lu catalog icons with template states, point sizes and vector representations; distinct semantic pairs; none of %lu removed names among %lu resource files", (unsigned long)meanings.count, (unsigned long)removed.count, (unsigned long)files);
    }
    return 0;
}

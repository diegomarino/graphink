#import "RSModernImages.h"

BOOL RSRegisterModernCursors(NSBundle *bundle, NSError **error)
{
    NSArray *names = @[@"GraphinkDrawCursor", @"GraphinkFillCursor"];
    NSArray *files = @[@"gs-draw-cursor", @"gs-fill-cursor"];
    NSMutableArray<NSImage *> *images = [NSMutableArray array];
    for (NSString *file in files) {
        NSURL *url = [bundle URLForResource:file withExtension:@"pdf" subdirectory:@"ModernCursors"];
        NSImage *image = url ? [[[NSImage alloc] initWithContentsOfURL:url] autorelease] : nil;
        if (!image.isValid || ![image.representations.firstObject isKindOfClass:[NSPDFImageRep class]]) {
            if (error)
                *error = [NSError errorWithDomain:@"GraphSketcherImages" code:2 userInfo:@{NSLocalizedDescriptionKey: @"The graph cursor resources are missing or invalid."}];
            return NO;
        }
        image.size = NSMakeSize(20, 20);
        image.template = NO;
        [images addObject:image];
    }
    for (NSUInteger index = 0; index < names.count; index++) {
        [[NSImage imageNamed:names[index]] setName:nil];
        if (![images[index] setName:names[index]]) {
            if (error)
                *error = [NSError errorWithDomain:@"GraphSketcherImages" code:3 userInfo:@{NSLocalizedDescriptionKey: @"Unable to register graph cursor images."}];
            return NO;
        }
    }
    return YES;
}

NSCursor *RSGraphCursor(BOOL fill)
{
    NSImage *image = [NSImage imageNamed:fill ? @"GraphinkFillCursor" : @"GraphinkDrawCursor"];
    if (!image)
        return nil;
    // NSCursor uses logical points from the flipped image's top-left; match the SVG tip.
    return [[[NSCursor alloc] initWithImage:image hotSpot:fill ? NSMakePoint(2, 3) : NSMakePoint(2, 18)] autorelease];
}

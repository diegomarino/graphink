// Launch-time method replacement checks (#31), driven by Checks/check-launch-swizzles.py.
//
// launch FRAMEWORKS THREADS: starts THREADS threads that create NSErrors and call the other
// methods Omni replaces in Release that any thread can reach (+[NSBundle bundleForClass:],
// +[NSBundle bundleWithIdentifier:], -[NSConditionLock lockWhenCondition:beforeDate:], -[NSColor set]),
// before any Omni framework is loaded. The main thread then dlopens the frameworks and sends
// +[OBObject class], which runs Omni's load actions from +[OBObject initialize] as the app and the
// graphink helper do, while the threads keep calling. Afterwards it checks which image each
// implementation comes from: NSError's must be Foundation's, the others Omni's (so the threads called
// them while they were being replaced).
//
// control FRAMEWORKS THREADS CYCLES: measures whether this harness can observe the window at all.
// Each cycle makes a fresh class, lets the threads call its method, then replaces it with
// OBReplaceMethodImplementation, once storing the original from its return value (the pattern #31
// removed) and once with OBSetOriginalImplementation first. A replacement that finds its original
// still NULL counts a hit instead of crashing. The old pattern must show hits (the harness reaches
// the window) and the stored-first pattern none.
//
// No window, no NSApplication, no Graphink code.
#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <pthread.h>
#import <stdatomic.h>
#import <OmniBase/OBUtilities.h>

static atomic_bool stop;
static atomic_long launchCalls;
static atomic_int threadsStarted;

static NSString *imageName(IMP imp)
{
    Dl_info info;
    if (!imp || !dladdr((const void *)imp, &info) || !info.dli_fname)
        return @"(none)";
    return [[NSString stringWithUTF8String:info.dli_fname] lastPathComponent];
}

static void *launchThread(void *unused)
{
    @autoreleasepool {
        NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:4 pixelsHigh:4 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
        NSImage *patternImage = [[NSImage alloc] initWithSize:NSMakeSize(2, 2)];
        NSArray *colors = @[[NSColor colorWithCalibratedRed:0.1 green:0.2 blue:0.3 alpha:1], [NSColor colorWithCalibratedWhite:0.5 alpha:1],
                            [NSColor colorWithDeviceRed:0.3 green:0.2 blue:0.1 alpha:1], [NSColor colorWithDeviceWhite:0.4 alpha:1],
                            [NSColor colorWithDeviceCyan:0.1 magenta:0.2 yellow:0.3 black:0.4 alpha:1], [NSColor colorWithPatternImage:patternImage]];
        NSConditionLock *lock = [[NSConditionLock alloc] initWithCondition:0];
        [NSGraphicsContext setCurrentContext:context];
        atomic_fetch_add(&threadsStarted, 1);
        NSInteger code = 0;
        while (!atomic_load(&stop)) {
            @autoreleasepool {
                code++;
                NSError *error = [NSError errorWithDomain:@"com.graphink.launch-swizzle-check" code:code userInfo:@{@"n": @(code)}];
                NSError *other = [[NSError alloc] initWithDomain:NSCocoaErrorDomain code:code userInfo:nil];
                if (error.code != code || other.code != code)
                    abort();
                [other release];
                if ([NSBundle bundleForClass:[NSError class]] == nil || [NSBundle bundleWithIdentifier:@"com.apple.Foundation"] == nil)
                    abort();
                if (![lock lockWhenCondition:0 beforeDate:[NSDate dateWithTimeIntervalSinceNow:1]])
                    abort();
                [lock unlock];
                for (NSColor *color in colors)
                    [color set];
                atomic_fetch_add(&launchCalls, 1);
            }
        }
        [NSGraphicsContext setCurrentContext:nil];
        [lock release];
        [patternImage release];
        [bitmap release];
    }
    return NULL;
}

static pthread_t *startThreads(int count, void *(*body)(void *))
{
    pthread_t *threads = calloc((size_t)count, sizeof(pthread_t));
    for (int i = 0; i < count; i++)
        if (pthread_create(&threads[i], NULL, body, NULL))
            abort();
    return threads;
}

static void joinThreads(pthread_t *threads, int count)
{
    atomic_store(&stop, YES);
    for (int i = 0; i < count; i++)
        pthread_join(threads[i], NULL);
    free(threads);
}

static void waitForCalls(atomic_long *counter, long atLeast)
{
    long target = atomic_load(counter) + atLeast;
    while (atomic_load(counter) < target)
        sched_yield();
}

static BOOL loadFrameworks(NSString *frameworks)
{
    for (NSString *name in @[@"OmniBase", @"OmniFoundation", @"OmniQuartz", @"OmniAppKit"]) {
        NSString *path = [frameworks stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.framework/%@", name, name]];
        if (!dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL)) {
            fprintf(stderr, "FAIL dlopen %s: %s\n", path.UTF8String, dlerror());
            return NO;
        }
    }
    return YES;
}

static int launchMode(NSString *frameworks, int threadCount)
{
    pthread_t *threads = startThreads(threadCount, launchThread);
    while (atomic_load(&threadsStarted) < threadCount)
        sched_yield();
    waitForCalls(&launchCalls, threadCount * 4);
    long beforeLoad = atomic_load(&launchCalls);
    if (!loadFrameworks(frameworks))
        return 1;
    Class obObject = NSClassFromString(@"OBObject");
    if (!obObject) {
        fprintf(stderr, "FAIL OBObject missing after loading OmniBase\n");
        return 1;
    }
    long beforeInstall = atomic_load(&launchCalls);
    [obObject class]; // +[OBObject initialize] runs the load actions, as at app and helper launch.
    long afterInstall = atomic_load(&launchCalls);
    waitForCalls(&launchCalls, threadCount * 4);
    joinThreads(threads, threadCount);
    long total = atomic_load(&launchCalls);

    __block BOOL ok = YES;
    NSMutableDictionary *images = [NSMutableDictionary dictionary];
    void (^expect)(NSString *, Class, SEL, NSString *, BOOL) = ^(NSString *label, Class cls, SEL sel, NSString *image, BOOL equal) {
        NSString *found = imageName(OBOriginalImplementation(cls, sel));
        images[label] = found;
        if ([found isEqualToString:image] != equal) {
            fprintf(stderr, "FAIL %s implementation is in %s\n", label.UTF8String, found.UTF8String);
            ok = NO;
        }
    };
    expect(@"-[NSError initWithDomain:code:userInfo:]", [NSError class], @selector(initWithDomain:code:userInfo:), @"OmniBase", NO);
    expect(@"+[NSBundle bundleForClass:]", object_getClass([NSBundle class]), @selector(bundleForClass:), @"OmniFoundation", YES);
    expect(@"+[NSBundle bundleWithIdentifier:]", object_getClass([NSBundle class]), @selector(bundleWithIdentifier:), @"OmniFoundation", YES);
    expect(@"-[NSConditionLock lockWhenCondition:beforeDate:]", [NSConditionLock class], @selector(lockWhenCondition:beforeDate:), @"OmniFoundation", YES);
    NSArray *colorClasses = @[@"NSPatternColor", @"NSCalibratedRGBColor", @"NSCalibratedWhiteColor", @"NSDeviceRGBColor", @"NSDeviceWhiteColor", @"NSDeviceCMYKColor"];
    for (NSString *name in colorClasses) {
        Class cls = NSClassFromString(name);
        if (cls)
            expect([NSString stringWithFormat:@"-[%@ set]", name], cls, @selector(set), @"OmniAppKit", YES);
        else
            images[[NSString stringWithFormat:@"-[%@ set]", name]] = @"(class absent)";
    }
    NSDictionary *result = @{@"mode": @"launch", @"threads": @(threadCount), @"calls_before_load": @(beforeLoad),
                             @"calls_while_loading": @(beforeInstall - beforeLoad), @"calls_while_installing": @(afterInstall - beforeInstall), @"calls_after_install": @(total - afterInstall), @"implementations": images};
    NSData *json = [NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingSortedKeys error:NULL];
    printf("RESULT %s\n", [[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] autorelease].UTF8String);
    // Calls must land in each interval, or the run sampled nothing while the replacements went in.
    if (afterInstall <= beforeInstall)
        fprintf(stderr, "FAIL no calls while the load actions installed the replacements\n");
    if (!ok || beforeLoad <= 0 || afterInstall <= beforeInstall || total <= afterInstall)
        return 1;
    printf("PASS launch threads=%d\n", threadCount);
    return 0;
}

// Control: a fresh class per cycle, replaced while the threads call it.
static _Atomic(id) controlTarget;
static atomic_long controlCalls;
static atomic_long controlNullHits;
static SEL pingSelector;

static void originalPing(id self, SEL _cmd)
{
    atomic_fetch_add(&controlCalls, 1);
}

static void *controlThread(void *unused)
{
    atomic_fetch_add(&threadsStarted, 1);
    while (!atomic_load(&stop)) {
        id target = atomic_load(&controlTarget);
        if (target)
            ((void (*)(id, SEL))objc_msgSend)(target, pingSelector);
    }
    return NULL;
}

static long controlCycles(int cycles, BOOL storeFirst, IMP (*replace)(Class, SEL, IMP))
{
    long before = atomic_load(&controlNullHits);
    for (int cycle = 0; cycle < cycles; cycle++) {
        char name[64];
        snprintf(name, sizeof(name), "GraphinkSwizzleControl_%d_%d", storeFirst, cycle);
        Class cls = objc_allocateClassPair([NSObject class], name, 0);
        class_addMethod(cls, pingSelector, (IMP)originalPing, "v@:");
        objc_registerClassPair(cls);
        id target = class_createInstance(cls, 0);
        void (* volatile *slot)(id, SEL) = calloc(1, sizeof(*slot));
        IMP replacement = imp_implementationWithBlock(^(id receiver) {
            void (*original)(id, SEL) = *slot;
            if (original)
                original(receiver, pingSelector);
            else
                atomic_fetch_add(&controlNullHits, 1);
        });
        atomic_store(&controlTarget, target);
        waitForCalls(&controlCalls, 64);
        if (storeFirst) {
            OBSetOriginalImplementation(*slot, cls, pingSelector);
            replace(cls, pingSelector, replacement);
        } else {
            *slot = (void (*)(id, SEL))replace(cls, pingSelector, replacement);
        }
        waitForCalls(&controlCalls, 64);
    }
    return atomic_load(&controlNullHits) - before;
}

static int controlMode(NSString *frameworks, int threadCount, int cycles)
{
    if (!loadFrameworks(frameworks))
        return 1;
    IMP (*replace)(Class, SEL, IMP) = (IMP (*)(Class, SEL, IMP))dlsym(RTLD_DEFAULT, "OBReplaceMethodImplementation");
    if (!replace) {
        fprintf(stderr, "FAIL OBReplaceMethodImplementation not found\n");
        return 1;
    }
    pingSelector = sel_registerName("graphinkControlPing");
    pthread_t *threads = startThreads(threadCount, controlThread);
    while (atomic_load(&threadsStarted) < threadCount)
        sched_yield();
    long storedAfter = controlCycles(cycles, NO, replace);
    long storedFirst = controlCycles(cycles, YES, replace);
    atomic_store(&controlTarget, nil);
    joinThreads(threads, threadCount);
    printf("RESULT {\"cycles\":%d,\"mode\":\"control\",\"null_calls_original_stored_after\":%ld,\"null_calls_original_stored_first\":%ld,\"threads\":%d}\n",
           cycles, storedAfter, storedFirst, threadCount);
    if (storedAfter == 0) {
        fprintf(stderr, "FAIL control: the old pattern never exposed a NULL original, so this harness cannot see the window\n");
        return 1;
    }
    if (storedFirst != 0)
        return 1;
    printf("PASS control: stored-after exposes NULL originals, stored-first none\n");
    return 0;
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        if (argc == 4 && !strcmp(argv[1], "launch"))
            return launchMode([NSString stringWithUTF8String:argv[2]], atoi(argv[3]));
        if (argc == 5 && !strcmp(argv[1], "control"))
            return controlMode([NSString stringWithUTF8String:argv[2]], atoi(argv[3]), atoi(argv[4]));
        fprintf(stderr, "usage: %s launch FRAMEWORKS THREADS | control FRAMEWORKS THREADS CYCLES\n", argv[0]);
        return 2;
    }
}

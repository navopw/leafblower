// What only AppKit can do, behind plain C calls for `src/mac.blood`: the Trash, menus, Quick Look,
// the folder picker, folders dropped on the app, and updates. Everything here runs on the main thread,
// except lb_trash and lb_is_in_icloud.
#if !__has_feature(objc_arc)
#error "needs -fobjc-arc"
#endif
#import <Cocoa/Cocoa.h>
#import <Quartz/Quartz.h>
#import <objc/runtime.h>
#include <fcntl.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>

// The window's event queue, from Blood's ui package.
uint64_t blood_ui_post_event(uint64_t host, uint64_t kind, uint64_t mods, int64_t a, int64_t b);
enum { EV_MENU = 9 };

// Same numbers as `Command` in src/mac.blood.
enum {
    CMD_OPEN = 1, CMD_RESCAN, CMD_TRASH, CMD_QUICK_LOOK, CMD_REVEAL, CMD_COPY_PATH, CMD_BACK, CMD_FORWARD,
    CMD_UP, CMD_ENTER, CMD_HOME, CMD_FIND, CMD_INSPECTOR, CMD_ZOOM_IN, CMD_ZOOM_OUT, CMD_DROPPED,
    CMD_SYSTEM, CMD_CLEAR, CMD_SIDEBAR,
};

static uint64_t g_host;
static __weak NSWindow *g_window;
static NSString *g_dropped;

static int64_t copy_out(NSString *s, uint8_t *out, size_t cap) {
    const char *utf8 = s.fileSystemRepresentation;
    size_t n = utf8 ? strlen(utf8) : 0;
    if (n == 0 || n > cap) return -1;
    memcpy(out, utf8, n);
    return (int64_t)n;
}

static NSURL *url_of(const char *path) {
    return path && *path ? [NSURL fileURLWithFileSystemRepresentation:path isDirectory:NO relativeToURL:nil] : nil;
}

static void lb_send(int command) { blood_ui_post_event(g_host, EV_MENU, (uint64_t)command, 0, 0); }

static NSWindow *main_window(void) {
    // Sparkle opens windows with a title too.
    if (g_window) return g_window;
    for (NSWindow *w in NSApp.windows) {
        if ((w.styleMask & NSWindowStyleMaskTitled) && ![w isKindOfClass:NSPanel.class]) return w;
    }
    return nil;
}

// MARK: Trash

// Moves one item to the Trash. Writes where it went, or on failure (-1) why, NUL-terminated.
// `trashItemAtURL:` only ever moves; it has no mode that deletes.
int64_t lb_trash(const char *path, uint8_t *out, size_t cap) {
    @autoreleasepool {
        NSError *error = nil;
        NSURL *result = nil;
        NSURL *url = url_of(path);
        BOOL ok = url && [[[NSFileManager alloc] init] trashItemAtURL:url resultingItemURL:&result error:&error];
        // Moved, even if macOS does not say where to.
        if (ok) return MAX(copy_out(result.path, out, cap), 0);
        NSString *why = error.localizedDescription ?: @"macOS refused";
        strlcpy((char *)out, why.UTF8String, cap);
        return -1;
    }
}

// Desktop and Documents can be in iCloud without a trace of it in their paths.
int32_t lb_is_in_icloud(const char *path) {
    @autoreleasepool {
        NSNumber *is_in = nil;
        [url_of(path) getResourceValue:&is_in forKey:NSURLIsUbiquitousItemKey error:nil];
        return is_in.boolValue;
    }
}

// MARK: Menus, gestures and drops

@interface LBTarget : NSObject <NSMenuItemValidation, QLPreviewPanelDataSource, QLPreviewPanelDelegate>
@property(nonatomic) int chosen;
@property(nonatomic) uint32_t enabled;
@property(nonatomic, copy) NSArray<NSURL *> *previews;
@end

@implementation LBTarget
- (void)command:(NSMenuItem *)item { lb_send((int)item.tag); }
- (void)choose:(NSMenuItem *)item { self.chosen = (int)item.tag; }
- (BOOL)validateMenuItem:(NSMenuItem *)item { return (self.enabled >> item.tag) & 1u; }
- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    lb_send(CMD_SYSTEM);
}
- (NSInteger)numberOfPreviewItemsInPreviewPanel:(QLPreviewPanel *)panel { return (NSInteger)self.previews.count; }
- (id<QLPreviewItem>)previewPanel:(QLPreviewPanel *)panel previewItemAtIndex:(NSInteger)i { return self.previews[(NSUInteger)i]; }
- (BOOL)previewPanel:(QLPreviewPanel *)panel handleEvent:(NSEvent *)e {
    if (e.type == NSEventTypeKeyDown && [e.charactersIgnoringModifiers isEqualToString:@" "]) {
        [panel orderOut:nil];
        return YES;
    }
    return NO;
}
@end

static LBTarget *g_target;

// Sits in the window's responder chain, which is where Quick Look looks for its owner.
@interface LBResponder : NSResponder
@end
@implementation LBResponder
- (BOOL)acceptsPreviewPanelControl:(QLPreviewPanel *)panel { return YES; }
- (void)beginPreviewPanelControl:(QLPreviewPanel *)panel {
    panel.dataSource = g_target;
    panel.delegate = g_target;
}
- (void)endPreviewPanelControl:(QLPreviewPanel *)panel {
    panel.dataSource = nil;
    panel.delegate = nil;
}
@end

static LBResponder *g_responder;

// A window passes drags on to its delegate, which is `ui`'s and gets these methods added. A view of
// our own would do as well, but `ui` stops blurring behind glass once another view lies on top.
static NSString *folder_in(id<NSDraggingInfo> info) {
    NSArray<NSURL *> *urls = [info.draggingPasteboard readObjectsForClasses:@[ NSURL.class ]
                                                                   options:@{ NSPasteboardURLReadingFileURLsOnlyKey : @YES }];
    NSNumber *is_dir = nil;
    [urls.firstObject getResourceValue:&is_dir forKey:NSURLIsDirectoryKey error:nil];
    return is_dir.boolValue ? urls.firstObject.path : nil;
}
static NSDragOperation dragging_entered(id self, SEL _cmd, id<NSDraggingInfo> info) {
    return folder_in(info) ? NSDragOperationGeneric : NSDragOperationNone;
}
static BOOL perform_drag(id self, SEL _cmd, id<NSDraggingInfo> info) {
    g_dropped = folder_in(info);
    if (g_dropped) lb_send(CMD_DROPPED);
    return g_dropped != nil;
}

static NSMenuItem *add(NSMenu *menu, NSString *title, int command, NSString *key, NSEventModifierFlags mods, SEL action) {
    NSMenuItem *item = [menu addItemWithTitle:title action:action keyEquivalent:key];
    item.keyEquivalentModifierMask = mods;
    item.tag = command;
    item.target = g_target;
    return item;
}

static NSMenu *submenu(NSString *title, NSInteger at) {
    NSMenuItem *item = [[NSMenuItem alloc] init];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:title];
    item.submenu = menu;
    [NSApp.mainMenu insertItem:item atIndex:at];
    return menu;
}

static NSString *key(unichar c) { return [NSString stringWithCharacters:&c length:1]; }

static void build_menus(void) {
    const NSEventModifierFlags cmd = NSEventModifierFlagCommand, shift = NSEventModifierFlagShift, opt = NSEventModifierFlagOption;
    SEL go = @selector(command:);
    NSMenu *app = NSApp.mainMenu.itemArray.firstObject.submenu;
    [app insertItemWithTitle:@"About Leafblower" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@"" atIndex:0];
    [app insertItem:NSMenuItem.separatorItem atIndex:1];

    NSMenu *file = submenu(@"File", 1);
    add(file, @"Scan Folder…", CMD_OPEN, @"o", cmd, go);
    add(file, @"Scan Home Folder", CMD_HOME, @"h", cmd | shift, go);
    add(file, @"Scan Again", CMD_RESCAN, @"r", cmd, go);
    [file addItem:NSMenuItem.separatorItem];
    add(file, @"Quick Look", CMD_QUICK_LOOK, @"y", cmd, go);
    add(file, @"Show in Finder", CMD_REVEAL, @"r", cmd | opt, go);
    add(file, @"Copy Path", CMD_COPY_PATH, @"c", cmd | opt, go);
    [file addItem:NSMenuItem.separatorItem];
    add(file, @"Move to Trash…", CMD_TRASH, key(NSBackspaceCharacter), cmd, go);

    NSMenu *edit = [NSApp.mainMenu itemAtIndex:2].submenu;
    [edit addItem:NSMenuItem.separatorItem];
    add(edit, @"Find", CMD_FIND, @"f", cmd, go);
    add(edit, @"Deselect All", CMD_CLEAR, @"a", cmd | shift, go);

    NSMenu *view = [NSApp.mainMenu itemAtIndex:3].submenu;
    NSMenuItem *places = add(view, @"Show or Hide Sidebar", CMD_SIDEBAR, @"s", cmd | NSEventModifierFlagControl, go);
    NSMenuItem *list = add(view, @"Show or Hide List", CMD_INSPECTOR, @"i", cmd | opt, go);
    for (NSMenuItem *item in @[ list, places ]) {
        [view removeItem:item];
        [view insertItem:item atIndex:0];
    }
    [view insertItem:NSMenuItem.separatorItem atIndex:2];

    NSMenu *nav = submenu(@"Go", 4);
    add(nav, @"Back", CMD_BACK, @"[", cmd, go);
    add(nav, @"Forward", CMD_FORWARD, @"]", cmd, go);
    [nav addItem:NSMenuItem.separatorItem];
    add(nav, @"Enclosing Folder", CMD_UP, key(NSUpArrowFunctionKey), cmd, go);
    add(nav, @"Look Inside", CMD_ENTER, key(NSDownArrowFunctionKey), cmd, go);
}

// Opening a folder with the app, or dropping one on its Dock icon.
static void open_urls(id self, SEL _cmd, NSApplication *app, NSArray<NSURL *> *urls) {
    g_dropped = urls.firstObject.path;
    if (g_dropped) lb_send(CMD_DROPPED);
    // At launch, macOS waits up to five seconds for a window to come up in answer to this.
    [main_window() makeKeyAndOrderFront:nil];
}

void lb_install(uint64_t host) {
    @autoreleasepool {
        g_host = host;
        NSWindow *win = main_window();
        if (!win || g_target) return;
        g_window = win;
        g_target = [[LBTarget alloc] init];
        g_target.enabled = ~0u;
        build_menus();
        class_addMethod([NSApp.delegate class], @selector(application:openURLs:), (IMP)open_urls, "v@:@@");
        [NSApp addObserver:g_target forKeyPath:@"effectiveAppearance" options:0 context:nil];

        for (NSNotificationName name in @[ NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification, NSWorkspaceDidMountNotification,
                                           NSWorkspaceDidUnmountNotification, NSWorkspaceDidRenameVolumeNotification ]) {
            [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:name
                                                                        object:nil
                                                                         queue:NSOperationQueue.mainQueue
                                                                    usingBlock:^(NSNotification *n) { lb_send(CMD_SYSTEM); }];
        }

        g_responder = [[LBResponder alloc] init];
        g_responder.nextResponder = win.nextResponder;
        win.nextResponder = g_responder;

        Class delegate = [win.delegate class];
        class_addMethod(delegate, @selector(draggingEntered:), (IMP)dragging_entered, "Q@:@");
        class_addMethod(delegate, @selector(performDragOperation:), (IMP)perform_drag, "B@:@");
        [win registerForDraggedTypes:@[ NSPasteboardTypeFileURL ]];
        // AppKit may remember what a delegate can do from when it was set.
        id<NSWindowDelegate> of_window = win.delegate;
        win.delegate = nil;
        win.delegate = of_window;
        id<NSApplicationDelegate> of_app = NSApp.delegate;
        NSApp.delegate = nil;
        NSApp.delegate = of_app;

        [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskMagnify | NSEventMaskSwipe | NSEventMaskOtherMouseDown
                                              handler:^NSEvent *(NSEvent *e) {
            static double sum;
            static bool done;
            if (e.type == NSEventTypeSwipe) {
                if (e.deltaX != 0) lb_send(e.deltaX > 0 ? CMD_BACK : CMD_FORWARD);
            } else if (e.type == NSEventTypeOtherMouseDown) {
                if (e.buttonNumber == 3) lb_send(CMD_BACK);
                if (e.buttonNumber == 4) lb_send(CMD_FORWARD);
            } else {
                if (e.phase == NSEventPhaseBegan) { sum = 0; done = false; }
                sum += e.magnification;
                // One step per pinch: the map animates the rest.
                if (!done && fabs(sum) > 0.18) {
                    done = true;
                    lb_send(sum > 0 ? CMD_ZOOM_IN : CMD_ZOOM_OUT);
                }
            }
            return e;
        }];
        [win setFrameUsingName:@"LeafblowerMain"];
        [win setFrameAutosaveName:@"LeafblowerMain"];
    }
}

// MARK: Updates

// The part of Sparkle that is used here. It is loaded and not linked, so that tests and tools, which
// have no app around them, run without it.
@protocol LBUpdater <NSObject>
@property(nonatomic) BOOL automaticallyChecksForUpdates;
@property(nonatomic) BOOL automaticallyDownloadsUpdates;
@property(nonatomic, readonly) BOOL allowsAutomaticUpdates;
@end
@protocol LBUpdaterController <NSObject>
@property(nonatomic, readonly) id<LBUpdater> updater;
- (instancetype)initWithStartingUpdater:(BOOL)start updaterDelegate:(id)updater userDriverDelegate:(id)driver;
- (void)checkForUpdates:(id)sender;
@end

@interface LBUpdates : NSObject <NSMenuItemValidation>
@property(nonatomic) id<LBUpdaterController> sparkle;
@end

@implementation LBUpdates
- (void)toggleChecks:(NSMenuItem *)item {
    id<LBUpdater> updater = self.sparkle.updater;
    updater.automaticallyChecksForUpdates = !updater.automaticallyChecksForUpdates;
}
- (void)toggleInstalls:(NSMenuItem *)item {
    id<LBUpdater> updater = self.sparkle.updater;
    updater.automaticallyDownloadsUpdates = !updater.automaticallyDownloadsUpdates;
}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    id<LBUpdater> updater = self.sparkle.updater;
    BOOL is_checks = item.action == @selector(toggleChecks:);
    item.state = is_checks ? updater.automaticallyChecksForUpdates : updater.automaticallyDownloadsUpdates;
    return is_checks || updater.allowsAutomaticUpdates;
}
@end

static LBUpdates *g_updates;

// Lets Sparkle look for a new version on GitHub, and adds its commands to the app menu. The address
// and the key that updates are signed with are in assets/Info.plist. Does nothing outside of an app.
void lb_start_updates(void) {
    @autoreleasepool {
        if (g_updates) return;
        NSURL *url = [NSBundle.mainBundle.privateFrameworksURL URLByAppendingPathComponent:@"Sparkle.framework"];
        Class controller = [[NSBundle bundleWithURL:url] classNamed:@"SPUStandardUpdaterController"];
        if (!controller) return;
        g_updates = [[LBUpdates alloc] init];
        g_updates.sparkle = [(id<LBUpdaterController>)[controller alloc] initWithStartingUpdater:YES updaterDelegate:nil userDriverDelegate:nil];

        NSMenu *app = NSApp.mainMenu.itemArray.firstObject.submenu;
        [app insertItemWithTitle:@"Check for Updates…" action:@selector(checkForUpdates:) keyEquivalent:@"" atIndex:1].target = g_updates.sparkle;
        [app insertItemWithTitle:@"Check for Updates Automatically" action:@selector(toggleChecks:) keyEquivalent:@"" atIndex:2].target = g_updates;
        [app insertItemWithTitle:@"Install Updates Automatically" action:@selector(toggleInstalls:) keyEquivalent:@"" atIndex:3].target = g_updates;
    }
}

// Which menu commands make sense right now, one bit per command.
void lb_enable(uint32_t commands) { g_target.enabled = commands; }

// Shows the menu for an item under the pointer and waits. Returns the chosen command, or 0.
int32_t lb_item_menu(int32_t is_folder, int32_t count) {
    @autoreleasepool {
        NSMenu *menu = [[NSMenu alloc] init];
        menu.autoenablesItems = NO;
        SEL pick = @selector(choose:);
        g_target.chosen = 0;
        if (is_folder && count == 1) {
            add(menu, @"Look Inside", CMD_ENTER, key(NSDownArrowFunctionKey), NSEventModifierFlagCommand, pick);
            [menu addItem:NSMenuItem.separatorItem];
        }
        add(menu, @"Quick Look", CMD_QUICK_LOOK, @" ", 0, pick);
        add(menu, @"Show in Finder", CMD_REVEAL, @"r", NSEventModifierFlagCommand | NSEventModifierFlagOption, pick);
        add(menu, count == 1 ? @"Copy Path" : @"Copy Paths", CMD_COPY_PATH, @"c", NSEventModifierFlagCommand | NSEventModifierFlagOption, pick);
        [menu addItem:NSMenuItem.separatorItem];
        NSString *title = count == 1 ? @"Move to Trash…" : [NSString stringWithFormat:@"Move %d Items to Trash…", count];
        add(menu, title, CMD_TRASH, key(NSBackspaceCharacter), NSEventModifierFlagCommand, pick);
        [menu popUpMenuPositioningItem:nil atLocation:NSEvent.mouseLocation inView:nil];
        return g_target.chosen;
    }
}

int64_t lb_take_dropped(uint8_t *out, size_t cap) {
    NSString *path = g_dropped;
    g_dropped = nil;
    return path ? copy_out(path, out, cap) : 0;
}

// MARK: Small things

int64_t lb_pick_folder(uint8_t *out, size_t cap) {
    @autoreleasepool {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.canChooseDirectories = YES;
        panel.canChooseFiles = NO;
        panel.showsHiddenFiles = NO;
        panel.prompt = @"Scan";
        panel.message = @"Choose a folder to look into.";
        return [panel runModal] == NSModalResponseOK ? copy_out(panel.URL.path, out, cap) : 0;
    }
}

// Asked before the window opens, when `NSApp` is still nil; `sharedApplication` creates it.
int32_t lb_is_dark(void) {
    NSAppearanceName name = [NSApplication.sharedApplication.effectiveAppearance bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
    return [name isEqualToString:NSAppearanceNameDarkAqua];
}

int32_t lb_reduces_motion(void) { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }

// Glass shows what is behind the window only if the window itself has no backing.
void lb_see_through(int32_t on) {
    NSWindow *win = main_window();
    win.opaque = !on;
    win.backgroundColor = on ? NSColor.clearColor : NSColor.windowBackgroundColor;
    [win invalidateShadow];
}

int32_t lb_reduces_transparency(void) { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency; }

// `paths` holds `count` NUL-terminated paths, one after the other.
static NSArray<NSURL *> *urls_of(const char *paths, uint32_t count) {
    NSMutableArray<NSURL *> *urls = [NSMutableArray array];
    for (uint32_t i = 0; i < count; i++) {
        NSURL *url = url_of(paths);
        if (url) [urls addObject:url];
        paths += strlen(paths) + 1;
    }
    return urls;
}

void lb_reveal(const char *paths, uint32_t count) {
    @autoreleasepool { [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:urls_of(paths, count)]; }
}

// Shows the items in Quick Look, or closes it if it is open and `toggle` is set.
void lb_quick_look(const char *paths, uint32_t count, int32_t toggle) {
    @autoreleasepool {
        BOOL is_open = QLPreviewPanel.sharedPreviewPanelExists && QLPreviewPanel.sharedPreviewPanel.isVisible;
        if (!is_open && !toggle) return;
        g_target.previews = urls_of(paths, count);
        if (is_open && (toggle || count == 0)) {
            [QLPreviewPanel.sharedPreviewPanel orderOut:nil];
        } else if (is_open) {
            [QLPreviewPanel.sharedPreviewPanel reloadData];
        } else if (count > 0) {
            [QLPreviewPanel.sharedPreviewPanel makeKeyAndOrderFront:nil];
        }
    }
}

// Total bytes of the volume, and what macOS says is available on it, purgeable space included.
int32_t lb_capacity(const char *path, uint64_t *total, uint64_t *available) {
    @autoreleasepool {
        NSDictionary *v = [url_of(path) resourceValuesForKeys:@[ NSURLVolumeTotalCapacityKey, NSURLVolumeAvailableCapacityForImportantUsageKey, NSURLVolumeAvailableCapacityKey ]
                                                        error:nil];
        *total = [v[NSURLVolumeTotalCapacityKey] unsignedLongLongValue];
        *available = [v[NSURLVolumeAvailableCapacityForImportantUsageKey] unsignedLongLongValue];
        // Volumes that are not APFS leave the first one at zero.
        if (*available == 0) *available = [v[NSURLVolumeAvailableCapacityKey] unsignedLongLongValue];
        return *total > 0;
    }
}

// Mounted volumes a user would recognise, without the startup disk, each path ending in NUL.
int64_t lb_volumes(uint8_t *out, size_t cap) {
    @autoreleasepool {
        size_t n = 0;
        for (NSURL *url in [NSFileManager.defaultManager mountedVolumeURLsIncludingResourceValuesForKeys:nil options:NSVolumeEnumerationSkipHiddenVolumes]) {
            const char *path = url.fileSystemRepresentation;
            size_t len = strlen(path) + 1;
            if (strcmp(path, "/") == 0 || n + len > cap) continue;
            memcpy(out + n, path, len);
            n += len;
        }
        return (int64_t)n;
    }
}

// Only apps with Full Disk Access can open this file, and trying does not make macOS ask.
int32_t lb_has_full_access(void) {
    @autoreleasepool {
        NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/com.apple.TCC/TCC.db"];
        int fd = open(path.fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
        if (fd >= 0) close(fd);
        return fd >= 0;
    }
}

void lb_open_privacy_settings(void) {
    @autoreleasepool {
        [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"]];
    }
}

// Tooltips belong to macOS: they need no view of their own, and it knows when to show them.
static NSMutableArray<NSString *> *g_tips;

void lb_clear_tips(void) {
    [main_window().contentView removeAllToolTips];
    g_tips = [NSMutableArray array];
}

// In points from the top left of the window.
void lb_tip(double x, double y, double w, double h, const char *text) {
    @autoreleasepool {
        NSView *view = main_window().contentView;
        NSString *tip = @(text);
        // The view does not keep its owners alive.
        [g_tips addObject:tip];
        [view addToolTipRect:NSMakeRect(x, view.isFlipped ? y : view.bounds.size.height - y - h, w, h) owner:tip userData:NULL];
    }
}

// Same order as `Setting` in src/mac.blood.
static NSString *const SETTINGS[] = { @"ShowsPlaces", @"ShowsList", @"DraggedSidebar", @"DraggedList" };

int32_t lb_setting(int32_t which, int32_t fallback) {
    @autoreleasepool {
        NSNumber *value = [NSUserDefaults.standardUserDefaults objectForKey:SETTINGS[which]];
        return [value isKindOfClass:NSNumber.class] ? value.intValue : fallback;
    }
}

void lb_set_setting(int32_t which, int32_t value) {
    @autoreleasepool { [NSUserDefaults.standardUserDefaults setInteger:value forKey:SETTINGS[which]]; }
}

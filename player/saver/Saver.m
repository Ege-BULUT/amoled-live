// The Mac's screen saver, and so its moving lock screen: the page's player in a web view.
// The app keeps the wallpaper to show in <settings folder>/saver.
#import <ScreenSaver/ScreenSaver.h>
#import <WebKit/WebKit.h>
#import <pwd.h>

@interface AmoledSaver : ScreenSaverView <WKURLSchemeHandler>
@end

@implementation AmoledSaver {
    WKWebView *web;
}

- (instancetype)initWithFrame:(NSRect)frame isPreview:(BOOL)preview {
    if (!(self = [super initWithFrame:frame isPreview:preview])) return nil;
    self.wantsLayer = YES;
    self.layer.backgroundColor = NSColor.blackColor.CGColor;
    WKWebViewConfiguration *setup = [WKWebViewConfiguration new];
    setup.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    [setup setURLSchemeHandler:self forURLScheme:@"amoled"];
    web = [[WKWebView alloc] initWithFrame:self.bounds configuration:setup];
    web.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    web.underPageBackgroundColor = NSColor.blackColor;
    [self addSubview:web];
    return self;
}

- (void)startAnimation {
    [super startAnimation];
    [web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"amoled://saver/saver.html"]]];
}

- (void)stopAnimation {
    [super stopAnimation];
    [web loadHTMLString:@"" baseURL:nil];
}

// Keys and clicks belong to the lock screen.
- (NSView *)hitTest:(NSPoint)point { return nil; }

- (void)webView:(WKWebView *)view startURLSchemeTask:(id<WKURLSchemeTask>)task {
    // The home folder of the person, not that of the sandbox around a screen saver.
    NSString *home = @(getpwuid(getuid())->pw_dir), *name = task.request.URL.lastPathComponent;
    NSDictionary *types = @{@"html": @"text/html", @"js": @"text/javascript", @"png": @"image/png", @"json": @"application/json"};
    NSString *own = [[NSBundle bundleForClass:self.class].resourcePath stringByAppendingPathComponent:name];
    NSString *chosen = [[home stringByAppendingPathComponent:@"Library/Application Support/amoled-live/saver"] stringByAppendingPathComponent:name];
    NSData *data = [NSData dataWithContentsOfFile:own] ?: [NSData dataWithContentsOfFile:chosen];
    NSString *type = types[name.pathExtension] ?: @"application/octet-stream";
    [task didReceiveResponse:[[NSHTTPURLResponse alloc] initWithURL:task.request.URL statusCode:data ? 200 : 404 HTTPVersion:nil headerFields:@{@"Content-Type": type}]];
    if (data) [task didReceiveData:data];
    [task didFinish];
}

- (void)webView:(WKWebView *)view stopURLSchemeTask:(id<WKURLSchemeTask>)task {}
@end

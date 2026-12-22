// Offline layout of the two local images and paragraphs from Wawa's help.html.
// The guest sees a scrollable view without needing to start a browser or WebKit.
#import <AppKit/AppKit.h>
int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc != 3) return 1;
        NSString *dir = @(argv[1]);
        NSData *input = [[NSFileHandle fileHandleWithStandardInput] readDataToEndOfFile];
        NSArray *rows = [NSJSONSerialization JSONObjectWithData:input options:0 error:nil];
        const int width = 210, height = 16384;
        NSColorSpace *cs = NSColorSpace.sRGBColorSpace;
        CGContextRef ctx = CGBitmapContextCreate(NULL, width, height, 8, width*4,
            cs.CGColorSpace, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        if (!ctx || !rows.count) return 2;
        NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
        [[NSColor colorWithSRGBRed:1 green:0.954 blue:0.850 alpha:1] setFill];
        NSRectFill(NSMakeRect(0,0,width,height));
        int y = height - 4;
        for (NSArray *row in rows) {
            NSString *kind = row[0], *text = row[1];
            if ([kind isEqual:@"image"]) {
                NSImage *im = [[NSImage alloc] initWithContentsOfFile:[dir stringByAppendingPathComponent:text]];
                if (!im) return 3;
                CGFloat h = round(width*im.size.height/im.size.width);
                y -= h;
                [im drawInRect:NSMakeRect(0, y, width, h)];
            } else if (text.length) {
                BOOL h1 = [kind isEqual:@"p1"], h2 = [kind isEqual:@"p3"];
                NSColor *fg = [NSColor colorWithSRGBRed:0.19 green:0.12 blue:0.073 alpha:1];
                if (h1) fg = [NSColor colorWithSRGBRed:0.06 green:0.26 blue:0.50 alpha:1];
                if (h2) fg = [NSColor colorWithSRGBRed:0.57 green:0.13 blue:0.03 alpha:1];
                NSFont *font = [NSFont fontWithName:h1 || h2 ? @"PingFangSC-Semibold" : @"PingFangSC-Regular" size:h1 ? 14:12] ?: [NSFont systemFontOfSize:12];
                NSDictionary *attr = @{NSFontAttributeName:font, NSForegroundColorAttributeName:fg};
                NSSize size = NSMakeSize(width-8, CGFLOAT_MAX);
                NSStringDrawingOptions opts = NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading;
                int h = ceil([text boundingRectWithSize:size options:opts attributes:attr].size.height);
                y -= h;
                [text drawWithRect:NSMakeRect(4,y,width-8,h) options:opts attributes:attr];
            } else {
                y -= 5;
            }
            y -= 2;
            if (y < 10) return 4;
        }
        y -= 4;
        CGContextFlush(ctx);
        NSData *out = [NSData dataWithBytes:CGBitmapContextGetData(ctx) length:width*4*(height-y)];
        if (![out writeToFile:@(argv[2]) atomically:YES]) return 5;
        printf("Manual %d x %d\n", width, height-y);
        NSGraphicsContext.currentContext = nil;
        CGContextRelease(ctx);
    }
    return 0;
}

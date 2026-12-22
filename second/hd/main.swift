import AppKit
import QuartzCore

// Swift keyboard scan codes reach the existing Android keyboard adapter as EV_KEY.
let keys: [UInt16:Int] = [
    13:17, 0:30, 1:31, 2:32, 123:105, 124:106, 125:108, 126:103,
    38:36, 49:57, 40:37, 32:22, 37:38, 34:23, 31:24, 35:25,
    18:2, 19:3, 20:4, 21:5, 23:6, 22:7, 12:16, 29:11, 46:50,
    7:45, 51:14, 9:47, 36:28, 76:96, 3:33
]
let options = Array(CommandLine.arguments.dropFirst())
let width = 400, height = 240
guard options.count == 5, Int(options[3]) == width, Int(options[4]) == height else {
    fatalError("请使用 Play.command 启动。")
}
let pixelSize = CGSize(width: width, height: height)
let frameLength = width * height * 4
let color = CGColorSpace(name: CGColorSpace.sRGB)!

// Limit the main queue to one pending frame even when the window is being dragged.
final class Video {
    private let lock = NSLock()
    private var latest: Data?
    private let input = Pipe()
    private let output = Pipe()
    private let process = Process()
    var onFrame: ((Data) -> Void)?
    var onEnd: (() -> Void)?
    private var closed = false

    func start() throws {
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-I","-B","../pixel/bridge.py"] + options
        process.standardOutput = output
        process.standardInput = input
        signal(SIGPIPE, SIG_IGN)
        try process.run()
        DispatchQueue.global(qos: .userInteractive).async { [self] in
            let stream = output.fileHandleForReading
            while true {
                let data = autoreleasepool { () -> Data in
                    var bytes = stream.readData(ofLength: frameLength)
                    while bytes.count < frameLength {
                        let part = stream.readData(ofLength: frameLength - bytes.count)
                        if part.isEmpty { break }
                        bytes.append(part)
                    }
                    return bytes
                }
                guard data.count == frameLength else {break}
                let image=data
                lock.lock()
                let schedule = latest == nil
                latest = image
                lock.unlock()
                if schedule {
                    DispatchQueue.main.async { [self] in
                        lock.lock()
                        let frame = latest
                        latest = nil
                        lock.unlock()
                        if let frame, !closed { onFrame?(frame) }
                    }
                }
            }
            DispatchQueue.main.async { [self] in if !closed { onEnd?() } }
        }
    }
    func send(_ message: String) {
        if !closed { try? input.fileHandleForWriting.write(contentsOf:Data((message+"\n").utf8)) }
    }
    func close() {
        closed = true
        try? input.fileHandleForWriting.close()
        if process.isRunning { process.terminate() }
    }
}

final class GameView: NSView {
    let video = Video()
    private var current: Data?
    private var held = Set<UInt16>()
    private var finger: (Int,Int)?
    private(set) var canvas = CGRect.zero
    var hasFrame = false
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private(set) var gpu: MetalDisplay?
    private var zoom=1
    private(set) var mode=7
    private var previous=7
    private var choices=[NSMenuItem]()
    private var flip:NSMenuItem?
    func install() {
        wantsLayer=true
        layer?.backgroundColor=NSColor.black.cgColor
        do {
            let engine=try MetalDisplay()

            gpu=engine
            layer?.addSublayer(engine.layer)
            engine.didFail = { [weak self] in self?.fallBack() }
        }catch{
            fputs("HD disabled: "+String(describing:error)+"\n",stderr)
            fallBack()
        }
        video.onFrame = { [weak self] data in
            guard let self else { return }
            self.current = data
            self.submit()
            self.hasFrame = true
        }
    }
    func menu(_ display:NSMenu) {
        if gpu==nil {return}
        let toggle=display.addItem(withTitle:"对比原始像素",action:#selector(compare(_:)),keyEquivalent:"e")
        toggle.target=self
        flip=toggle
        for (name,id) in [("完整高清",7),("高清文字与轮廓",3),("仅高清文字",1),("场景增强与原版字体",6),("原始像素",0)] {
            let option=display.addItem(withTitle:name, action:#selector(pickMode(_:)),keyEquivalent:"")
            option.target=self
            option.tag=id
            choices.append(option)
        }
        display.addItem(.separator())
        updateTitle()
    }
    private func fallBack() {
        gpu?.layer.removeFromSuperlayer()
        gpu=nil
        mode=0
        updateTitle()
        needsDisplay=true
    }
    private func updateTitle() {
        let label=choices.first(where:{$0.tag==mode})?.title ?? "原始像素"
        window?.title = "荒凉国度 II  ·  \(zoom)×  ·  "+label
        for item in choices {item.state = item.tag==mode ? .on : .off}
        flip?.title = mode==0 ? "恢复增强画面" : "对比原始像素"
    }
    @objc func compare(_ sender:Any?) { change(mode==0 ? previous : 0) }
    @objc func pickMode(_ s:NSMenuItem){change(s.tag)}
    func change(_ newMode:Int) {
        guard gpu != nil else{return}
        if newMode != 0 { previous=newMode }
        mode=newMode
        updateTitle()
        submit()
    }
    private func submit(){
        if let gpu,let current {gpu.show(current,zoom:zoom,mode:mode)}
        else {needsDisplay=true}
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }
    override func layout(){
        super.layout()
        let ratio=window?.backingScaleFactor ?? 1
        let area=CGSize(width:bounds.width*ratio,height:bounds.height*ratio)
        let fit=min(area.width/pixelSize.width,area.height/pixelSize.height)
        guard fit>0 else{return}
        let scale=fit<1 ? fit:floor(fit+0.0001)
        zoom=max(1,Int(scale))
        let w=pixelSize.width*scale, h=pixelSize.height*scale
        canvas=CGRect(x:bounds.minX+floor((area.width-w)/2)/ratio,y:bounds.minY+floor((area.height-h)/2)/ratio,width:w/ratio,height:h/ratio)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let surface=gpu?.layer {
            surface.contentsScale=ratio
            surface.frame=canvas
            let target=CGSize(width:width*zoom,height:height*zoom)
            if surface.drawableSize != target {surface.drawableSize=target}
        }
        CATransaction.commit()
        updateTitle()
        submit()
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let cg=NSGraphicsContext.current?.cgContext else{return}
        cg.setFillColor(NSColor.black.cgColor)
        cg.fill(bounds)
        guard gpu==nil,let current,let provider=CGDataProvider(data:current as CFData),
          let image=CGImage(width:width,height:height,bitsPerComponent:8,bitsPerPixel:32,
            bytesPerRow:width*4,space:color,bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),
            provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent) else{return}
        cg.interpolationQuality = .none
        cg.draw(image,in:canvas)
    }
    override func keyDown(with e: NSEvent) {
        guard let code = keys[e.keyCode] else {
            if e.keyCode == 53, window?.styleMask.contains(.fullScreen) == true { window?.toggleFullScreen(nil) }
            return
        }
        guard e.modifierFlags.intersection([.command,.option,.control]).isEmpty,
              !e.isARepeat, held.insert(e.keyCode).inserted else { return }
        video.send("K \(code) 1")
    }
    override func keyUp(with e: NSEvent) {
        if let code = keys[e.keyCode], held.remove(e.keyCode) != nil { video.send("K \(code) 0") }
    }
    private func touch(_ event: NSEvent, begin: Bool) {
        let p = convert(event.locationInWindow, from:nil)
        guard canvas.width > 0, canvas.height > 0,
            begin ? canvas.contains(p) : finger != nil else { return }
        let x = max(0,min(width - 1,Int((p.x-canvas.minX)*pixelSize.width/canvas.width)))
        let y = max(0,min(height - 1,Int((canvas.maxY-p.y)*pixelSize.height/canvas.height)))
        if finger?.0 == x && finger?.1 == y { return }
        finger = (x,y)
        video.send("T \(x) \(y) 1")
    }
    private func releaseTouch() {
        if let (x,y) = finger { video.send("T \(x) \(y) 0"); finger = nil }
    }
    override func mouseDown(with event: NSEvent) { touch(event, begin:true) }
    override func mouseDragged(with event: NSEvent) { touch(event, begin:false) }
    override func mouseUp(with event: NSEvent) { releaseTouch() }
    func releaseAll() {
        for key in held { if let code = keys[key] { video.send("K \(code) 0") } }
        held.removeAll()
        releaseTouch()
    }
}


final class Host: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let view = GameView()
    var win: NSWindow!
    var exiting = false
    var failed = false
    func applicationDidFinishLaunching(_ note: Notification) {
        win = NSWindow(contentRect: CGRect(origin:.zero,size:pixelSize),
            styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.collectionBehavior = [.fullScreenPrimary]
        win.contentView = view
        win.contentMinSize = CGSize(width:320, height:192)
        win.contentAspectRatio = pixelSize
        view.install()
        let menu = NSMenu()
        let program = NSMenu()
        menu.addItem(withTitle:"游戏",action:nil,keyEquivalent:"").submenu = program
        program.addItem(withTitle:"隐藏窗口",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        program.addItem(withTitle:"退出游戏",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let display = NSMenu(title:"显示")
        menu.addItem(withTitle:"显示",action:nil,keyEquivalent:"").submenu = display
        view.menu(display)
        for i in 0...8 {
            let item = display.addItem(withTitle:i == 0 ? "适合屏幕" : "\(i)× 像素",
                action:#selector(resizeGame(_:)),keyEquivalent:String(i))
            item.target = self
            item.tag = i
        }
        display.addItem(.separator())
        display.addItem(withTitle:"切换全屏",action:#selector(NSWindow.toggleFullScreen(_:)),keyEquivalent:"f")
        display.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        NSApp.mainMenu = menu
        fit(0)
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(view)
        NSApp.activate(ignoringOtherApps:true)

        view.video.onEnd = { [weak self] in self?.error("画面连接已断开，请重新启动高清版。") }
        do { try view.video.start() }
        catch { self.error("画面服务未启动，请检查启动日志。"); return }
        DispatchQueue.main.asyncAfter(deadline:.now()+12) { [weak self] in
            if let self, !self.view.hasFrame { self.error("未收到游戏画面，请检查启动日志。") }
        }
    }

    @objc func resizeGame(_ sender:NSMenuItem) { fit(sender.tag) }
    func fit(_ request:Int) {
        guard !win.styleMask.contains(.fullScreen), let screen = win.screen ?? NSScreen.main else { return }
        let rect = screen.visibleFrame.insetBy(dx:6,dy:6)
        let available = win.contentRect(forFrameRect: rect)
        let ratio = screen.backingScaleFactor
        let limit = max(1, floor(min(available.width*ratio/pixelSize.width,available.height*ratio/pixelSize.height)))
        let smallest = ceil(max(320*ratio/pixelSize.width,192*ratio/pixelSize.height))
        let times = min(limit,max(smallest,request > 0 ? CGFloat(request) : limit))
        let size = CGSize(width:pixelSize.width*times/ratio, height:pixelSize.height*times/ratio)
        var target = win.frameRect(forContentRect:CGRect(origin:.zero,size:size))
        target.origin = CGPoint(x:floor(rect.midX-target.width/2),y:floor(rect.midY-target.height/2))
        win.setFrame(target, display:true)
    }
    func error(_ reason:String) {
        if exiting { return }
        failed = true
        exiting = true
        let alert = NSAlert()
        alert.messageText = reason
        alert.informativeText = "也可以用 Play.command --sharp 继续原存档。"
        alert.runModal()

        NSApp.terminate(nil)
    }
    func windowDidResignKey(_ note:Notification) { view.releaseAll() }
    func windowShouldClose(_ sender:NSWindow) -> Bool { NSApp.terminate(nil); return false }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        if !exiting && view.hasFrame {
            view.releaseAll()
            let alert = NSAlert()
            alert.messageText = "已在游戏里存档吗？"
            alert.informativeText = "退出会关闭模拟器。要保留进度，请在 SAVE 可用时按 V，等游戏提示已保存。"
            alert.addButton(withTitle:"继续游戏")
            alert.addButton(withTitle:"退出")
            if alert.runModal() != .alertSecondButtonReturn { return .terminateCancel }
        }
        exiting = true
        return .terminateNow
    }
    func applicationWillTerminate(_ note: Notification) { view.releaseAll(); view.video.close() }
}

let app = NSApplication.shared
let host = Host()
app.setActivationPolicy(.regular)

app.delegate = host
app.run()

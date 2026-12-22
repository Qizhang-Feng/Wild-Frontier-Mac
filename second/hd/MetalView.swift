import AppKit
import Metal
import QuartzCore

struct HDConfig {
    var zoom: UInt32
    var mode: UInt32
    var left: Int32 = 0
    var top: Int32 = 0
}

enum HDIssue:Error { case unavailable, resources, pipeline, render }
private let frameBytes=400*240*4
private let storage=400*240*MemoryLayout<Pixel>.stride

final class MetalDisplay {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let edge: MTLComputePipelineState
    let raster: MTLRenderPipelineState
    let atlas: MTLTexture
    let layer=CAMetalLayer()
    private let buffers:[MTLBuffer]
    private let codes: MTLBuffer
    private let work=DispatchQueue(label:"wf2.render",qos:.userInteractive)
    private let gate=DispatchSemaphore(value:3)
    private var turn=0
    private let lock=NSLock()
    private var waiting:(Data,Int,Int)?
    private var busy=false
    private var timestamp=0.0
    private var total=0
    private var drawTime=0.0
    private var gpuTime=0.0
    private var skipped=0
    private var texts=0, assets=0, detail=0
    let diagnostic:Bool
    var didFail:(()->Void)?
    init(diagnostics:Bool=false) throws {
        guard let gpu=MTLCreateSystemDefaultDevice(),let q=gpu.makeCommandQueue() else {throw HDIssue.unavailable}
        device=gpu;queue=q
        diagnostic=diagnostics
        let source=try String(contentsOfFile:"Pixel.metal",encoding:.utf8)
        let lib=try gpu.makeLibrary(source:source,options:nil)
        guard let compute=lib.makeFunction(name:"analyze") else {throw HDIssue.pipeline}
        edge=try gpu.makeComputePipelineState(function:compute)
        let descriptor=MTLRenderPipelineDescriptor()
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        descriptor.vertexFunction=lib.makeFunction(name:"triangle")
        descriptor.fragmentFunction=lib.makeFunction(name:"compose")
        raster=try gpu.makeRenderPipelineState(descriptor:descriptor)
        let spec=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.r8Unorm,width:2048,height:2048,mipmapped:false)
        spec.usage = .shaderRead
        spec.storageMode = .shared
        guard let texture=gpu.makeTexture(descriptor:spec) else {throw HDIssue.resources}
        atlas=texture
        var pixels=[UInt8](repeating:0,count:2048*2048)
        let slots=hdPrepare(&pixels)
        guard slots>=0 else {throw HDIssue.resources}
        pixels.withUnsafeBytes { b in
            texture.replace(region:MTLRegionMake2D(0,0,2048,2048),mipmapLevel:0,withBytes:b.baseAddress!,bytesPerRow:2048)
        }
        guard let mask=gpu.makeBuffer(length:400*240*4,options:.storageModePrivate) else {throw HDIssue.resources}
        codes=mask
        buffers=try (0..<3).map { _ in
            guard let b=gpu.makeBuffer(length:storage,options:.storageModeShared) else {throw HDIssue.resources}
            return b
        }
        layer.device=gpu
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace=CGColorSpace(name:CGColorSpace.sRGB)
        layer.displaySyncEnabled=true
        layer.maximumDrawableCount=3
        layer.framebufferOnly = !diagnostics
        layer.minificationFilter = .nearest
        layer.magnificationFilter = .nearest
        layer.isOpaque=true
        layer.allowsNextDrawableTimeout=true
        if diagnostics {print("GPU",gpu.name,"glyph templates",slots)}
    }
    private func encode(_ cfg:HDConfig,_ input:MTLBuffer,_ surface:MTLTexture) throws -> MTLCommandBuffer {
        var param=cfg
        let bytes=MemoryLayout<HDConfig>.stride
        guard let cmd=queue.makeCommandBuffer(),let k=cmd.makeComputeCommandEncoder() else {throw HDIssue.render}
        k.setComputePipelineState(edge)
        k.setBuffer(input,offset:0,index:0)
        k.setBuffer(codes,offset:0,index:1)
        k.setBytes(&param,length:bytes,index:2)
        k.dispatchThreads(MTLSize(width:400,height:240,depth:1),threadsPerThreadgroup:MTLSize(width:16,height:8,depth:1))
        k.endEncoding()
        let target=MTLRenderPassDescriptor()
        target.colorAttachments[0].texture=surface
        target.colorAttachments[0].loadAction = .dontCare
        target.colorAttachments[0].storeAction = .store
        guard let r=cmd.makeRenderCommandEncoder(descriptor:target) else {throw HDIssue.render}
        r.setRenderPipelineState(raster)
        r.setFragmentBuffer(input,offset:0,index:0)
        r.setFragmentBuffer(codes,offset:0,index:1)
        r.setFragmentBytes(&param,length:bytes,index:2)
        r.setFragmentTexture(atlas,index:0)
        r.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:3)
        r.endEncoding()
        return cmd
    }
    private func prepare(_ data:Data,_ b:MTLBuffer,_ mode:Int) -> Counts {
        precondition(data.count==frameBytes)
        return data.withUnsafeBytes { memory in
            hdAnalyze(memory.bindMemory(to:UInt32.self).baseAddress!,b.contents().assumingMemoryBound(to:Pixel.self),Int32(mode))
        }
    }
    // One replaceable frame, never a FIFO of old gameplay. Mouse and keyboard
    // events stay on the UI thread while the subpixel pass runs on the GPU.
    func show(_ frame:Data,zoom:Int,mode:Int) {
        lock.lock()
        if waiting != nil {skipped+=1}
        waiting=(frame,zoom,mode)
        let schedule = !busy
        busy=true
        lock.unlock()
        if schedule {work.async { [self] in
            while true {
                lock.lock()
                guard let (data,size,flags)=waiting else {busy=false;lock.unlock();return}
                waiting=nil
                lock.unlock()
                autoreleasepool { draw(data,size,flags) }
            }
        }}
    }
    private func draw(_ data:Data,_ zoom:Int,_ mode:Int) {
        gate.wait()
        let start=CACurrentMediaTime()
        let buffer=buffers[turn]
        let counts=prepare(data,buffer,mode)
        let duration=CACurrentMediaTime()-start
        guard let drawable=layer.nextDrawable(),drawable.texture.width==400*zoom,
              drawable.texture.height==240*zoom else {gate.signal();return}
        do {
            let cmd=try encode(HDConfig(zoom:UInt32(zoom),mode:UInt32(mode)),buffer,drawable.texture)
            turn=(turn+1)%3
            cmd.addCompletedHandler { [self] result in
                gate.signal()
                if result.status == .error { report(result.error);return }
                if diagnostic {
                    let now=CACurrentMediaTime()
                    lock.lock()
                    if timestamp==0 {timestamp=now}
                    total+=1; drawTime+=duration;gpuTime+=result.gpuEndTime-result.gpuStartTime
                    texts+=Int(counts.glyphs);assets+=Int(counts.tiles);detail+=Int(counts.detailed)
                    if now-timestamp>=3 {
                        let f=Double(total)
                        print(String(format:"mode %d zoom %d  %.2f fps  lost %d  CPU %.2fms GPU %.2fms  text %d match %d detail %d",mode,zoom,f/(now-timestamp),skipped,1000*drawTime/f,1000*gpuTime/f,texts/total,assets/total,detail/total))
                        timestamp=now;total=0;skipped=0;drawTime=0;gpuTime=0;texts=0;assets=0;detail=0
                    }
                    lock.unlock()
                }
            }
            #if PLAYTEST
            lock.lock()
            let requested=snapshot
            snapshot=nil
            lock.unlock()
            if let name=requested { capture(cmd,drawable.texture,name) }
            #endif
            cmd.present(drawable)
            cmd.commit()
        }catch{gate.signal();report(error)}
    }
    private func report(_ problem:Error?) {
        fputs("HD display: "+String(describing:problem)+"\n",stderr)
        DispatchQueue.main.async { [weak self] in self?.didFail?() }
    }
    #if PLAYTEST
    private var snapshot:String?
    func grab(_ name:String) {
        lock.lock();snapshot=name;lock.unlock()
    }
    private func capture(_ cmd:MTLCommandBuffer,_ image:MTLTexture,_ name:String) {
        let w=image.width, h=image.height, length=4*w*h
        let copy=device.makeBuffer(length:length,options:.storageModeShared)!
        let blit=cmd.makeBlitCommandEncoder()!
        blit.copy(from:image,sourceSlice:0,sourceLevel:0,sourceOrigin:MTLOrigin(),sourceSize:MTLSize(width:w,height:h,depth:1),
            to:copy,destinationOffset:0,destinationBytesPerRow:4*w,destinationBytesPerImage:length)
        blit.endEncoding()
        cmd.addCompletedHandler { _ in
            DispatchQueue.global().async{
                let data=Data(bytes:copy.contents(),count:length)
                let info=CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedFirst.rawValue))
                let shot=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:4*w,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:info,provider:CGDataProvider(data:data as CFData)!,decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
                let png=NSBitmapImageRep(cgImage:shot).representation(using:.png,properties:[:])!
                try! png.write(to:URL(fileURLWithPath:"../../logs/hd-game-"+name+".png"))
            }
        }
    }
    #endif
    #if CHECK
    func inspect(_ data:Data,zoom:Int,mode:Int)throws -> (Data,Counts,Double) {
        let s=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:400*zoom,height:240*zoom,mipmapped:false)
        s.storageMode = .shared
        s.usage = .renderTarget
        let input=device.makeBuffer(length:storage,options:.storageModeShared)!
        let stats=prepare(data,input,mode)
        let out=device.makeTexture(descriptor:s)!
        let cmd=try encode(HDConfig(zoom:UInt32(zoom),mode:UInt32(mode)),input,out)
        cmd.commit()
        cmd.waitUntilCompleted()
        if let err=cmd.error {throw err}
        var bytes=Data(count:frameBytes*zoom*zoom)
        bytes.withUnsafeMutableBytes { b in
            out.getBytes(b.baseAddress!,bytesPerRow:1600*zoom,from:MTLRegionMake2D(0,0,400*zoom,240*zoom),mipmapLevel:0)
        }
        return (bytes,stats,1000*(cmd.gpuEndTime-cmd.gpuStartTime))
    }
    #endif
}

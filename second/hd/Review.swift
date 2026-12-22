import AppKit
@main struct Test {
 static func main() throws {
    let renderer=try MetalDisplay(diagnostics:true)
    let srgb=CGColorSpace(name:CGColorSpace.sRGB)!
    for name in CommandLine.arguments.dropFirst() {
        let url=URL(fileURLWithPath:name)
        guard let src=CGImageSourceCreateWithURL(url as CFURL,nil),let image=CGImageSourceCreateImageAtIndex(src,0,nil) else{fatalError("no sample")}
        precondition(image.width==400 && image.height==240)
        var data=Data(count:400*240*4)
        data.withUnsafeMutableBytes{b in
            let ctx=CGContext(data:b.baseAddress,width:400,height:240,bitsPerComponent:8,bytesPerRow:1600,space:srgb,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image,in:CGRect(x:0,y:0,width:400,height:240))
        }
        var prior:Data?
        let zoom=Int(ProcessInfo.processInfo.environment["CHECK_ZOOM"] ?? "3")!
        for m in [0,1,3,7] {
            let (d,st,t)=try renderer.inspect(data,zoom:zoom,mode:m)
            let tag=url.deletingPathExtension().lastPathComponent
            var diff=0
            let pixels = [UInt8](d)
            if let prev=prior {
                let old = [UInt8](prev)
                for i in stride(from:0,to:pixels.count,by:4){
                    if pixels[i] != old[i] || pixels[i+1] != old[i+1] || pixels[i+2] != old[i+2] {diff+=1}
                }
            }else{
                let original=[UInt8](data)
                let rw=zoom*400
                for j in 0..<(pixels.count/4) {
                    let pos=((j/rw)/zoom)*400 + (j%rw)/zoom
                    precondition(pixels[4*j]==original[4*pos+2])
                    precondition(pixels[4*j+1]==original[4*pos+1])
                    precondition(pixels[4*j+2]==original[4*pos])
                }
            }
            prior=d
            print(tag,"mode",m,"changed",diff,"glyphs",st.glyphs,"matches",st.tiles,String(format:"%.3f ms GPU",t))
            let info=CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedFirst.rawValue))
            let result=CGImage(width:400*zoom,height:240*zoom,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:1600*zoom,space:srgb,bitmapInfo:info,provider:CGDataProvider(data:d as CFData)!,decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
            let png=NSBitmapImageRep(cgImage:result).representation(using:.png,properties:[:])!
            try png.write(to:URL(fileURLWithPath:"../../logs/hd-\(tag)-\(zoom)-\(m).png"))
        }
    }
 }
}

import AppKit
let size=NSSize(width:1024,height:1024)
let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1024,pixelsHigh:1024,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
func color(_ hex:Int,_ a:CGFloat=1)->NSColor{NSColor(srgbRed:CGFloat(hex>>16)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:a)}
func pill(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat)->NSBezierPath{NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:r,yRadius:r)}
let tile=pill(101,101,822,822,191)
NSGraphicsContext.saveGraphicsState()
let sh=NSShadow();sh.shadowColor=color(0x000000,0.32);sh.shadowBlurRadius=29;sh.shadowOffset=NSSize(width:0,height:-20);sh.set()
color(0x141414).setFill();tile.fill();NSGraphicsContext.restoreGraphicsState()
NSGradient(colors:[color(0x080808),color(0x171717),color(0x353535)],atLocations:[0,0.54,1],colorSpace:.deviceRGB)!.draw(in:tile,angle:62)
NSGraphicsContext.saveGraphicsState();tile.addClip()
NSGradient(starting:color(0x5A5A5A,0.62),ending:color(0x333333,0))!.draw(fromCenter:NSPoint(x:275,y:921),radius:0,toCenter:NSPoint(x:275,y:921),radius:640,options:[])
for (i,h) in [170,480,116,480,170].enumerated(){
 let w:CGFloat=i==1 || i==3 ? 96:72
 let path=pill(512+CGFloat(i-2)*126-w/2,512-CGFloat(h)/2,w,CGFloat(h),w/2)
 NSGraphicsContext.saveGraphicsState();sh.shadowColor=color(0x000000,0.34);sh.shadowOffset=NSSize(width:0,height:-14);sh.shadowBlurRadius=22;sh.set();color(0x999999,0.85).setFill();path.fill();NSGraphicsContext.restoreGraphicsState()
 NSGradient(colors:[color(0xD7D7D7),color(0xFCFCFC),color(0xFFFFFF)],atLocations:[0,0.46,1],colorSpace:.deviceRGB)!.draw(in:path,angle:72)
 path.lineWidth=3;color(0xFFFFFF,0.64).setStroke();path.stroke()
}
NSGraphicsContext.restoreGraphicsState();tile.lineWidth=4;color(0xFFFFFF,0.38).setStroke();tile.stroke()
try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"icon.png"))

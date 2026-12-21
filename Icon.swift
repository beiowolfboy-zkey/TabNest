import AppKit
let icon = NSImage(size: NSSize(width:1024,height:1024))
icon.lockFocus()
func glass(_ rect:NSRect,_ radius:CGFloat,_ a:NSColor,_ b:NSColor){
    let p=NSBezierPath(roundedRect:rect,xRadius:radius,yRadius:radius)
    NSGraphicsContext.saveGraphicsState()
    let shadow=NSShadow()
    shadow.shadowColor=NSColor.black.withAlphaComponent(0.24)
    shadow.shadowBlurRadius=23
    shadow.shadowOffset=NSSize(width:0,height:-12)
    shadow.set()
    b.setFill();p.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting:a,ending:b)!.draw(in:p,angle:-65)
    NSColor.white.withAlphaComponent(0.58).setStroke();p.lineWidth=5;p.stroke()
}
func blue(_ g:CGFloat,_ b:CGFloat)->NSColor { NSColor(srgbRed:0.02,green:g,blue:b,alpha:1) }
glass(NSRect(x:92,y:92,width:840,height:840),194,blue(0.83,1),blue(0.13,0.75))
for i in 0...2 {
 let x=CGFloat(326-66*i),y=CGFloat(440-90*i)
 glass(NSRect(x:x,y:y,width:504,height:332),66,NSColor.white.withAlphaComponent(0.9),blue(0.58+CGFloat(i)*0.08,1))
 for n in 0..<3 {
 NSColor.white.setFill(); NSBezierPath(ovalIn:NSRect(x:x+42+CGFloat(n)*37,y:y+265,width:21,height:21)).fill()
 }
}
icon.unlockFocus()
let rep=NSBitmapImageRep(data:icon.tiffRepresentation!)!
try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/icon.png"))

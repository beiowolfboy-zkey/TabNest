import Cocoa
import UniformTypeIdentifiers
import ServiceManagement

let pref = UserDefaults.standard
let zh = Locale.preferredLanguages.first?.hasPrefix("zh") == true
func L(_ cn:String,_ en:String)->String { zh ? cn : en }
let colors:[NSColor] = [.controlAccentColor,.systemBlue,.systemPurple,.systemPink,.systemOrange,.systemGreen,.systemTeal,.systemGray]
let colorNames = [L("默认","Default"),L("蓝","Blue"),L("紫","Purple"),L("粉","Pink"),L("橙","Orange"),L("绿","Green"),L("青","Teal"),L("灰","Gray")]
var height:CGFloat { CGFloat(pref.integer(forKey:"height")) }
var ceilingY:CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }
func flip(_ r:CGRect)->CGRect { CGRect(x:r.minX,y:ceilingY-r.maxY,width:r.width,height:r.height) }
func screenFor(_ r:CGRect)->NSScreen {
 NSScreen.screens.max { a,b in
  func area(_ s:NSScreen)->CGFloat { let i=s.frame.intersection(r); return i.width*i.height }
  return area(a)<area(b)
 }!
}
func fit(_ rect:CGRect,_ screen:NSScreen?=nil)->CGRect {
 let v=(screen ?? screenFor(rect)).visibleFrame
 let w=min(rect.width,v.width),h=min(rect.height,v.height-height)
 return CGRect(x:max(v.minX,min(rect.minX,v.maxX-w)),y:max(v.minY,min(rect.minY,v.maxY-height-h)),width:w,height:h).integral
}
func read(_ e:AXUIElement,_ key:String)->CFTypeRef? {
 var val:CFTypeRef?
 AXUIElementCopyAttributeValue(e,key as CFString,&val)
 return val
}
func frameOf(_ e:AXUIElement)->CGRect? {
 guard let p=read(e,"AXPosition"),let s=read(e,"AXSize"),CFGetTypeID(p)==AXValueGetTypeID(),CFGetTypeID(s)==AXValueGetTypeID() else{return nil}
 var r=CGRect.zero
 guard AXValueGetValue(p as! AXValue,.cgPoint,&r.origin), AXValueGetValue(s as! AXValue,.cgSize,&r.size) else{return nil}
 return flip(r)
}
typealias WindowIDProc = @convention(c) (AXUIElement,UnsafeMutablePointer<CGWindowID>)->AXError
let windowIDProc:WindowIDProc? = dlsym(UnsafeMutableRawPointer(bitPattern:-2),"_AXUIElementGetWindow").map{unsafeBitCast($0,to:WindowIDProc.self)}
func number(_ e:AXUIElement)->UInt32 {
 var id:UInt32=0
 _=windowIDProc?(e,&id)
 return id
}
func visibleIDs()->[UInt32] {
 let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],0) as? [[String:Any]] ?? []
 return list.compactMap { ($0["kCGWindowLayer"] as? Int)==0 ? $0["kCGWindowNumber"] as? UInt32 : nil }
}
struct Record:Codable {
 var bundle:String,title:String,alias:String,color:Int
}
final class Tab {
 let ax:AXUIElement,app:NSRunningApplication,id:UInt32
 var title:String,alias="",color=0
 var name:String {app.localizedName ?? "App"}
 var bundle:String {app.bundleIdentifier ?? name}
 var label:String {alias.isEmpty ? (title.isEmpty ? name:title):alias}
 var record:Record {Record(bundle:bundle,title:title,alias:alias,color:color)}
 var frame:CGRect? {frameOf(ax)}
 var minimized:Bool {read(ax,"AXMinimized") as? Bool == true}
 var full:Bool {read(ax,"AXFullScreen") as? Bool == true}
 init(_ e:AXUIElement,_ a:NSRunningApplication) {
  ax=e;app=a;id=number(e);title=read(e,"AXTitle") as? String ?? ""
  color=(pref.dictionary(forKey:"rules")?[bundle] as? Int) ?? 0
 }
 func place(_ rect:CGRect){
  guard let old=frame,old != rect,!full,!minimized else{return}
  var r=flip(rect)
  func move(){AXUIElementSetAttributeValue(ax,"AXPosition" as CFString,AXValueCreate(.cgPoint,&r.origin)!)}
  if rect.origin != old.origin {move()}
  if rect.size != old.size {
   AXUIElementSetAttributeValue(ax,"AXSize" as CFString,AXValueCreate(.cgSize,&r.size)!)
   move()
   // AppKit can clamp growth against the old screen edge until after the move.
   if frame?.size != rect.size {
    AXUIElementSetAttributeValue(ax,"AXSize" as CFString,AXValueCreate(.cgSize,&r.size)!)
    move()
   }
  }
 }
 func raise(){
  if minimized {AXUIElementSetAttributeValue(ax,"AXMinimized" as CFString,kCFBooleanFalse)}
  app.unhide()
  app.activate(options:[])
  AXUIElementSetAttributeValue(ax,"AXMain" as CFString,kCFBooleanTrue)
  AXUIElementPerformAction(ax,"AXRaise" as CFString)
 }
 func close(){
  if let btn=read(ax,"AXCloseButton"){AXUIElementPerformAction(btn as! AXUIElement,"AXPress" as CFString)}
 }
}
func windows(_ only:pid_t?=nil)->[Tab] {
 guard AXIsProcessTrusted() else{return []}
 let ids=visibleIDs()
 let exclude=pref.stringArray(forKey:"exclude") ?? []
 var result=[Tab]()
 for a in NSWorkspace.shared.runningApplications where (only == nil ? a.activationPolicy == .regular : a.processIdentifier==only) && a != NSRunningApplication.current && !exclude.contains(a.bundleIdentifier ?? "") {
  let e=AXUIElementCreateApplication(a.processIdentifier)
  AXUIElementSetMessagingTimeout(e,0.15)
  for w in read(e,"AXWindows") as? [AXUIElement] ?? [] {
   guard read(w,"AXSubrole") as? String == "AXStandardWindow",let r=frameOf(w),r.width>120,r.height>70 else{continue}
   let t=Tab(w,a)
   if ids.contains(t.id) && !t.full {result.append(t)}
  }
 }
 return result.sorted{(ids.firstIndex(of:$0.id) ?? 999)<(ids.firstIndex(of:$1.id) ?? 999)}
}
final class Command:NSMenuItem {
 var run:()->Void = {}
 init(_ title:String,_ action:@escaping ()->Void){
  super.init(title:title,action:#selector(go),keyEquivalent:"")
  run=action;target=self
 }
 required init(coder:NSCoder){fatalError()}
 @objc func go(){run()}
}
extension NSMenu {
 @discardableResult func item(_ text:String,_ checked:Bool=false,_ action:@escaping ()->Void)->NSMenuItem{
  let i=Command(text,action);addItem(i);if checked{i.state = .on};return i
 }
 func sub(_ text:String)->NSMenu {let m=NSMenu();item(text){}.submenu=m;return m}
 func line(){addItem(.separator())}
}
func prompt(_ title:String,_ current:String)->String? {
 let a=NSAlert();a.messageText=title
 let field=NSTextField(frame:NSRect(x:0,y:0,width:300,height:26));field.stringValue=current
 a.accessoryView=field;a.window.initialFirstResponder=field
 a.addButton(withTitle:L("确定","OK"));a.addButton(withTitle:L("取消","Cancel"))
 NSApp.activate(ignoringOtherApps:true)
 return a.runModal() == .alertFirstButtonReturn ? field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines):nil
}
func panel()->NSPanel {
 let p=NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
 p.isOpaque=false;p.backgroundColor = .clear;p.hidesOnDeactivate=false
 p.hasShadow=true;p.collectionBehavior=[.transient,.ignoresCycle];p.isReleasedWhenClosed=false
 return p
}
struct Saved:Codable {
 var name:String,color:Int,locked:Bool,rect:CGRect,tabs:[Record],index:Int,second:Int?,vertical:Bool,ratio:CGFloat
}
func parts(_ r:CGRect,_ vertical:Bool,_ ratio:CGFloat)->[CGRect] {
 let n=round(((vertical ? r.height:r.width)-6)*ratio)
 if vertical {return [CGRect(x:r.minX,y:r.maxY-n,width:r.width,height:n),CGRect(x:r.minX,y:r.minY,width:r.width,height:r.height-n-6),CGRect(x:r.minX,y:r.maxY-n-6,width:r.width,height:6)]}
 return [CGRect(x:r.minX,y:r.minY,width:n,height:r.height),CGRect(x:r.minX+n+6,y:r.minY,width:r.width-n-6,height:r.height),CGRect(x:r.minX+n,y:r.minY,width:6,height:r.height)]
}
var groups=[Group]()
func owner(_ t:Tab)->Group? {groups.first{$0.tabs.contains(where:{$0.id==t.id})}}
final class Divider:NSView {
 weak var group:Group?
 override func mouseDragged(with event:NSEvent){
  guard let g=group else{return}
  let p=NSEvent.mouseLocation,r=g.rect
  g.ratio=min(0.75,max(0.25,g.vertical ? (r.maxY-p.y)/r.height:(p.x-r.minX)/r.width))
  g.layout()
 }
 override func resetCursorRects(){addCursorRect(bounds,cursor:group?.vertical == true ? .resizeUpDown:.resizeLeftRight)}
}

final class Group {
 var tabs:[Tab],active:Tab,second:Tab?,rect:CGRect
 var name="",color=0,locked=false,vertical=false,ratio:CGFloat=0.5
 var zoomBack:CGRect?,pausedUntil=Date(),hidden=false,needsSync=false
 let bar=panel(),divider=panel(),view=Strip()
 var label:String {name.isEmpty ? tabs.map{$0.name}.joined(separator:" · "):name}
 var saved:Saved {Saved(name:name,color:color,locked:locked,rect:rect,tabs:tabs.map{$0.record},index:tabs.firstIndex{$0===active} ?? 0,second:tabs.firstIndex{$0===second},vertical:vertical,ratio:ratio)}
 init(_ ts:[Tab],_ frame:CGRect){
  tabs=ts;active=ts[0];rect=fit(frame)
  view.group=self;bar.contentView=view
  let d=Divider();d.group=self;divider.contentView=d;divider.backgroundColor = .controlAccentColor
  groups.append(self)
 }
 func position(){
  let b=CGRect(x:rect.minX,y:rect.maxY,width:rect.width,height:height)
  if bar.frame != b {bar.setFrame(b,display:true)}
  view.needsDisplay=true
  if second != nil {
   divider.setFrame(parts(rect,vertical,ratio)[2],display:true)
   divider.invalidateCursorRects(for:divider.contentView!)
  }else{divider.orderOut(nil)}
 }
 func show(_ id:UInt32){
  if !bar.isVisible || hidden {hidden=false}
  bar.order(.above,relativeTo:Int(id))
  if second != nil {divider.order(.above,relativeTo:Int(id))}
 }
 func hide(){hidden=true;bar.orderOut(nil);divider.orderOut(nil)}
 func layout(){
  let p=parts(rect,vertical,ratio)
  for t in tabs where !t.app.isHidden {
   t.place(second == nil ? rect : (t===second ? p[1]:p[0]))
  }
  position()
  pausedUntil=Date().addingTimeInterval(0.28)
 }
 func select(_ t:Tab){
  guard tabs.contains(where:{$0===t}) else{return}
  if second === t {second=active}
  active=t
  second?.raise();active.raise()
  layout();view.reveal();show(t.id)
 }
 func zoom(){
  if let old=zoomBack {rect=fit(old);zoomBack=nil}
  else {zoomBack=rect;rect=fit(screenFor(rect).visibleFrame)}
  layout()
 }
 func dissolve(){
  if second != nil {second=nil;layout()}
  hide();groups.removeAll{$0===self}
 }
 func drop(_ t:Tab,_ point:CGPoint?=nil){
  tabs.removeAll{$0===t}
  second=nil
  if let point=point {t.place(fit(CGRect(x:point.x-rect.width/2,y:point.y-rect.height,width:rect.width,height:rect.height)));t.raise()}
  if tabs.count<2 {tabs.first?.place(rect);dissolve();return}
  if t===active {active=tabs[0]}
  layout();view.reveal()
 }
 func add(_ t:Tab){
  guard !locked,owner(t) !== self,owner(t)?.locked != true else{return}
  owner(t)?.drop(t);tabs.append(t);select(t)
 }
 func sync(_ ids:[UInt32],_ slow:Bool){
  guard Date()>pausedUntil,!view.dragging else{return}
  if slow {
   for t in tabs {
    var obj:CFTypeRef?
    let err=AXUIElementCopyAttributeValue(t.ax,"AXTitle" as CFString,&obj)
    if t.app.isTerminated || err == .invalidUIElement {drop(t);return}
    if let title=obj as? String,t.title != title {t.title=title;view.needsDisplay=true}
   }
  }
  let visible=ids.compactMap{id in tabs.first{$0.id==id}}
  guard let top=visible.first else{if !hidden{hide()};return}
  if top.full {if !hidden {hide()};return}
  if hidden && top===active {layout()}
  if top !== active && top !== second {
   if active.minimized && !hidden {
    for t in tabs where t !== active {AXUIElementSetAttributeValue(t.ax,"AXMinimized" as CFString,kCFBooleanTrue)}
    hide();return
   }
   active=top;view.reveal();layout()
  }
  if let r=top.frame {
   if second == nil && rect != r {
    let adjusted=fit(r)
    rect=adjusted
    if NSEvent.pressedMouseButtons & 1 == 0 {layout()} else {needsSync=true;position()}
   } else if second != nil && slow && NSEvent.pressedMouseButtons == 0 {
    let expected=parts(rect,vertical,ratio)[top===second ? 1:0]
    if r != expected {layout()}
   }
  }
  if needsSync && NSEvent.pressedMouseButtons == 0 {needsSync=false;layout()}
  if hidden || !bar.isVisible || slow {show(top.id)}
 }
}
func makeGroup(_ ts:[Tab]) {
 let free=ts.filter{owner($0)==nil}
 guard free.count>1,let r=free[0].frame else{return}
 let g=Group(free,r);g.select(free[0])
}
func pickColor(_ menu:NSMenu,_ selected:Int,_ apply:@escaping(Int)->Void) {
 for i in colors.indices {menu.item(colorNames[i],i==selected){apply(i)}}
}
func candidates(_ menu:NSMenu,_ ts:[Tab],_ choose:@escaping(Tab)->Void){
 if ts.isEmpty {menu.addItem(withTitle:L("没有可用窗口","No available windows"),action:nil,keyEquivalent:"");return}
 for t in ts {
  let item=menu.item(String((t.name+"  ·  "+t.label).prefix(72))){choose(t)}
  let icon=t.app.icon?.copy() as? NSImage;icon?.size=NSSize(width:16,height:16);item.image=icon
 }
}
extension Group {
 func menu(_ tab:Tab?)->NSMenu {
  let m=NSMenu()
  if let t=tab {
   m.item(L("重命名标签…","Rename Tab…")){if let s=prompt(L("标签名（留空恢复）","Tab name (blank resets)"),t.alias){t.alias=s;self.view.needsDisplay=true}}
   pickColor(m.sub(L("标签颜色","Tab Color")),t.color){t.color=$0;self.view.needsDisplay=true}
   pickColor(m.sub(L("为此应用自动配色","Default App Color")),t.color){i in
    var rules=pref.dictionary(forKey:"rules") ?? [:];rules[t.bundle]=i;pref.set(rules,forKey:"rules")
    for g in groups {for x in g.tabs where x.bundle==t.bundle{x.color=i};g.view.needsDisplay=true}
   }
   if !locked {
    m.item(L("移出分组","Detach Tab")){self.drop(t,CGPoint(x:self.rect.midX+40,y:self.rect.maxY-44))}
    m.item(L("关闭此窗口","Close This Window")){t.close()}
   }
   m.line()
  }
  m.item(L("重命名分组…","Rename Group…")){if let s=prompt(L("分组名","Group name"),self.name){self.name=s;self.view.needsDisplay=true}}
  pickColor(m.sub(L("分组颜色","Group Color")),color){self.color=$0;self.view.needsDisplay=true}
  m.item(L("保存分组","Save Group")){savePreset(self)}
  m.item(L("锁定分组","Lock Group"),locked){self.locked.toggle();self.view.needsDisplay=true}
  m.item(L("最大化 / 还原","Maximize / Restore")){self.zoom()}
  m.item(L("最小化分组","Minimize Group")){
   for x in self.tabs {AXUIElementSetAttributeValue(x.ax,"AXMinimized" as CFString,kCFBooleanTrue)}
   self.hide()
  }
  if NSScreen.screens.count>1 {
   let screens=m.sub(L("移到显示器","Move to Display"))
   for s in NSScreen.screens {screens.item(s.localizedName){self.rect=fit(CGRect(origin:s.visibleFrame.origin,size:self.rect.size),s);self.layout()}}
  }
  if !locked {
   let others=groups.filter{$0 !== self && !$0.locked}
   if !others.isEmpty {
    let merge=m.sub(L("合并分组","Merge Group"))
    for o in others {merge.item(o.label){o.dissolve();self.tabs+=o.tabs;self.layout()}}
   }
   m.line()
   m.item(L("解散分组，保留窗口","Dissolve Group, Keep Windows")){self.dissolve()}
   m.item(L("关闭组内全部窗口…","Close All Windows…")){
    let a=NSAlert();a.messageText=L("请求关闭组内所有窗口？","Close all windows in the group?")
    a.addButton(withTitle:L("取消","Cancel"));a.addButton(withTitle:L("关闭全部","Close All"))
    if a.runModal() == .alertSecondButtonReturn {self.tabs.forEach{$0.close()}}
   }
  }
  return m
 }
 func splitMenu()->NSMenu{
  let m=NSMenu()
  if second != nil {m.item(L("退出分屏","Exit Split View")){self.second=nil;self.select(self.active)}}
  for v in [false,true]{
   let sub=m.sub(v ? L("上下分屏","Top and Bottom"):L("左右分屏","Side by Side"))
   candidates(sub,tabs.filter{$0 !== active}){t in self.second=t;self.vertical=v;self.select(self.active)}
  }
  return m
 }
}

final class Strip:NSView {
 weak var group:Group?
 var start=CGPoint.zero,original=CGRect.zero,pressed:Tab?,dragging=false,offset=0
 override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
 var count:Int { group?.tabs.count ?? 1 }
 var slots:Int { min(count,max(1,Int((bounds.width-4-height*3)/104))) }
 var width:CGFloat { (bounds.width-height*3-4)/CGFloat(slots) }
 func reveal(){
  guard let g=group,let i=g.tabs.firstIndex(where:{$0===g.active}) else{return}
  offset=max(0,min(max(0,count-slots),min(i,max(offset,i-slots+1))))
  needsDisplay=true
 }
 func index(_ x:CGFloat)->Int? {
  guard width>0,x>=2,x<2+width*CGFloat(slots) else{return nil}
  let i=Int((x-2)/width)+offset
  return i<count ? i:nil
 }
 override func draw(_ dirtyRect:NSRect){
  guard let g=group else{return}
  offset=min(offset,max(0,count-slots))
  let back=NSBezierPath(roundedRect:bounds,xRadius:9,yRadius:9)
  NSColor.windowBackgroundColor.withAlphaComponent(CGFloat(pref.double(forKey:"opacity"))).setFill();back.fill()
  colors[g.color].withAlphaComponent(0.12).setFill();back.fill()
  let size=min(height-10,18)
  let style=NSMutableParagraphStyle();style.lineBreakMode = .byTruncatingTail
  let font=NSFont.systemFont(ofSize:12,weight:pref.bool(forKey:"bold") ? .bold:.medium)
  for j in 0..<slots {
   let t=g.tabs[offset+j],x=CGFloat(j)*width+2,selected=t===g.active || t===g.second
   let c=colors[t.color==0 ? g.color:t.color]
   let tile=CGRect(x:x+1,y:3,width:width-2,height:height-6)
   if selected {c.withAlphaComponent(0.22).setFill();NSBezierPath(roundedRect:tile,xRadius:6,yRadius:6).fill()}
   if selected || t.color != 0 {c.setFill();NSBezierPath(roundedRect:CGRect(x:x+9,y:2,width:width-18,height:2),xRadius:1,yRadius:1).fill()}
   t.app.icon?.draw(in:CGRect(x:x+8,y:(height-size)/2,width:size,height:size))
   let badge=badges[t.name].map{"["+$0+"] "} ?? ""
   let s=(g.locked && j==0 ? "• ":"")+badge+t.label
   (s as NSString).draw(in:CGRect(x:x+size+14,y:(height-16)/2,width:max(0,width-size-21),height:16),withAttributes:[.font:font,.paragraphStyle:style,.foregroundColor:selected ? NSColor.labelColor:NSColor.secondaryLabelColor])
  }
  for (i,key) in ["chevron.down","rectangle.split.2x1","plus"].enumerated(){
   let icon=NSImage(systemSymbolName:key,accessibilityDescription:nil)
   icon?.draw(in:CGRect(x:bounds.width-height*CGFloat(3-i)+(height-16)/2,y:(height-16)/2,width:16,height:16))
  }
  toolTip=g.label
 }
 override func scrollWheel(with event:NSEvent){
  offset=min(max(0,count-slots),max(0,offset+(event.scrollingDeltaY+event.scrollingDeltaX<0 ? 1:-1)));needsDisplay=true
 }
 override func rightMouseDown(with event:NSEvent){
  guard let g=group else{return}
  NSMenu.popUpContextMenu(g.menu(index(event.locationInWindow.x).map{g.tabs[$0]}),with:event,for:self)
 }
 override func otherMouseDown(with event:NSEvent){
  if event.buttonNumber==2,let g=group,!g.locked,let i=index(event.locationInWindow.x){g.tabs[i].close()}
 }
 override func mouseDown(with event:NSEvent){
  guard let g=group else{return}
  let x=event.locationInWindow.x
  pressed=nil;dragging=false
  if let i=index(x){
   start=NSEvent.mouseLocation;original=g.rect;pressed=g.tabs[i]
   if event.clickCount==2 {g.zoom();pressed=nil}
   return
  }
  let m=NSMenu()
  if x>bounds.width-height {
   if g.locked{return}
   candidates(m,windows().filter{owner($0) == nil}){g.add($0)}
  }else if x>bounds.width-height*2 {
   NSMenu.popUpContextMenu(g.splitMenu(),with:event,for:self);return
  }else {
   candidates(m,g.tabs){g.select($0)}
   m.line();m.item(L("分组管理","Manage Group")){}.submenu=g.menu(nil)
  }
  NSMenu.popUpContextMenu(m,with:event,for:self)
 }
 override func mouseDragged(with event:NSEvent){
  guard let g=group,pressed != nil else{return}
  let p=NSEvent.mouseLocation,dx=p.x-start.x,dy=p.y-start.y
  if hypot(dx,dy)>5 {dragging=true}
  if dragging && (g.locked || event.modifierFlags.contains(.option)){
   g.rect=fit(original.offsetBy(dx:dx,dy:dy));g.layout()
  }
 }
 override func mouseUp(with event:NSEvent){
  defer{pressed=nil;dragging=false}
  guard let g=group,let t=pressed else{return}
  if !dragging {g.select(t);return}
  guard !g.locked,!event.modifierFlags.contains(.option) else{return}
  let p=NSEvent.mouseLocation
  if let dest=groups.first(where:{$0 !== g && $0.bar.isVisible && $0.bar.frame.contains(p)}) {dest.add(t)}
  else if g.bar.frame.insetBy(dx:0,dy:-10).contains(p),let i=index(event.locationInWindow.x) {
   g.tabs.removeAll{$0===t};g.tabs.insert(t,at:min(i,g.tabs.count));needsDisplay=true
  }else{g.drop(t,p)}
 }
}

func savedList(_ key:String)->[Saved] {
 guard let data=pref.data(forKey:key) else{return []}
 return (try? JSONDecoder().decode([Saved].self,from:data)) ?? []
}
func storeList(_ list:[Saved],_ key:String){
 if let data=try? JSONEncoder().encode(list),data != pref.data(forKey:key){pref.set(data,forKey:key)}
}
func savePreset(_ g:Group){
 guard let name=prompt(L("保存为","Save as"),g.label),!name.isEmpty else{return}
 var list=savedList("presets").filter{$0.name != name}
 var s=g.saved;s.name=name;list.append(s);storeList(list,"presets")
}
func restore(_ list:[Saved],_ notify:Bool=false) {
 guard !list.isEmpty else{return}
 var pool=windows().filter{owner($0)==nil}
 var missed=0
 for s in list {
  var matched=[Int:Tab]()
  for (i,r) in s.tabs.enumerated(){
   let choices=pool.indices.filter{pool[$0].bundle==r.bundle}
   guard let j=choices.first(where:{pool[$0].title==r.title}) ?? (choices.count==1 && s.tabs.filter{$0.bundle==r.bundle}.count==1 ? choices.first:nil) else {missed+=1;continue}
   let t=pool.remove(at:j);t.alias=r.alias;t.color=r.color;matched[i]=t
  }
  let tabs=s.tabs.indices.compactMap{matched[$0]}
  if tabs.count<2 {continue}
  let g=Group(tabs,s.rect);g.name=s.name;g.color=s.color;g.locked=s.locked;g.vertical=s.vertical;g.ratio=s.ratio
  g.active=matched[s.index] ?? tabs[0];g.second=s.second.flatMap{matched[$0]}
  if g.second===g.active {g.second=nil}
  g.select(g.active)
 }
 if notify && missed>0 {let a=NSAlert();a.messageText=L("有窗口未匹配，请先打开对应窗口。","Some windows were unavailable. Open them first.");a.runModal()}
}
final class Drag {
 var down=false,start=CGPoint.zero,source:Tab?,target:Tab?,initial=CGRect.zero
 var pool=[Tab](),hover=Date(),ready=false
 let overlay=panel()
 init(){
  overlay.ignoresMouseEvents=true;overlay.level = .floating
  overlay.backgroundColor=NSColor.controlAccentColor.withAlphaComponent(0.19)
  overlay.hasShadow=false
 }
 func reset(){source=nil;target=nil;pool=[];ready=false;overlay.orderOut(nil)}
 func poll(){
  let p=NSEvent.mouseLocation
  let pressed=NSEvent.pressedMouseButtons & 1 != 0
  let shift=NSEvent.modifierFlags.contains(.shift)
  defer{down=pressed}
  if !pressed {
   if down,ready,let t=target,let s=source {
    if let g=owner(t){g.add(s)}
    else if let r=t.frame,owner(s)==nil {let g=Group([t,s],r);g.select(s)}
   }
   if down {reset()}
   return
  }
  if !down {
   start=p
   guard shift,!groups.contains(where:{$0.bar.isVisible && $0.bar.frame.contains(p)}) else{return}
   var hit:AXUIElement?
   let sys=AXUIElementCreateSystemWide()
   AXUIElementSetMessagingTimeout(sys,0.12)
   var pid:pid_t=0
   if AXUIElementCopyElementAtPosition(sys,Float(p.x),Float(ceilingY-p.y),&hit) == .success,let hit=hit {
    AXUIElementGetPid(hit,&pid)
   }
   if pid==0 {pid=NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0}
   guard pid>0,let t=windows(pid).first(where:{$0.frame?.contains(p)==true}),owner(t)==nil,let r=t.frame else{return}
   source=t;initial=r;return
  }
  guard let s=source else{return}
  guard shift else{reset();return}
  guard let r=s.frame,r.origin != initial.origin,hypot(p.x-start.x,p.y-start.y)>5 else{return}
  if pool.isEmpty {pool=windows().filter{$0.id != s.id}}
  let dest=groups.first{$0.bar.isVisible && $0.bar.frame.contains(p)}?.active ?? pool.first{$0.frame?.contains(p)==true}
  if dest?.id != target?.id {hover=Date();ready=false;overlay.orderOut(nil);target=dest}
  guard let t=dest,owner(t)?.locked != true,let f=t.frame,Date().timeIntervalSince(hover)>=pref.double(forKey:"delay") else{return}
  if !ready {overlay.setFrame(f,display:true);overlay.orderFrontRegardless();ready=true}
 }
}
func applyStyle(){
 let key=pref.string(forKey:"appearance") ?? ""
 NSApp.appearance=key.isEmpty ? nil:NSAppearance(named:NSAppearance.Name(key))
 for g in groups {g.rect=fit(g.rect);g.layout()}
}
var badges=[String:String]()
func refreshBadges(){
 var values=[String:String]()
 if pref.bool(forKey:"badges"),let dock=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.dock").first {
  let root=AXUIElementCreateApplication(dock.processIdentifier)
  AXUIElementSetMessagingTimeout(root,0.1)
  let wanted=Set(groups.flatMap{$0.tabs.map{$0.name}})
  for list in read(root,"AXChildren") as? [AXUIElement] ?? [] {
   for item in read(list,"AXChildren") as? [AXUIElement] ?? [] {
    if let name=read(item,"AXTitle") as? String,wanted.contains(name),
       let value=read(item,"AXStatusLabel") as? String,!value.isEmpty {
     values[name]=String(value.prefix(6))
    }
   }
  }
 }
 if values != badges {badges=values;for g in groups {g.view.needsDisplay=true}}
}
struct Options:Codable {
 var height:Int,opacity:Double,delay:Double,bold:Bool,appearance:String,restore:Bool,badges:Bool
 var auto:[String],exclude:[String],rules:[String:Int]
 init(){
  height=pref.integer(forKey:"height");opacity=pref.double(forKey:"opacity");delay=pref.double(forKey:"delay")
  bold=pref.bool(forKey:"bold");appearance=pref.string(forKey:"appearance") ?? ""
  restore=pref.bool(forKey:"restore");badges=pref.bool(forKey:"badges")
  auto=pref.stringArray(forKey:"auto") ?? [];exclude=pref.stringArray(forKey:"exclude") ?? []
  rules=pref.dictionary(forKey:"rules") as? [String:Int] ?? [:]
 }
 func apply() throws {
  guard [26,30,34,38,42].contains(height),(0.5...1).contains(opacity),(0...1).contains(delay),
    ["","NSAppearanceNameAqua","NSAppearanceNameDarkAqua"].contains(appearance),
    rules.values.allSatisfy({colors.indices.contains($0)}) else{throw CocoaError(.fileReadCorruptFile)}
  let data=try JSONEncoder().encode(self)
  if let fields=try JSONSerialization.jsonObject(with:data) as? [String:Any] {
   for (key,value) in fields {pref.set(value,forKey:key)}
  }
  applyStyle();refreshBadges()
 }
}
func transfer(_ importing:Bool){
 NSApp.activate(ignoringOtherApps:true)
 do {
  if importing {
   let panel=NSOpenPanel();panel.allowedContentTypes=[.json]
   if panel.runModal() == .OK,let url=panel.url {
    let settings=try JSONDecoder().decode(Options.self,from:Data(contentsOf:url))
    try settings.apply()
   }
  }else{
   let panel=NSSavePanel();panel.nameFieldStringValue="TabNest.json"
   if panel.runModal() == .OK,let url=panel.url {
    let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
    try encoder.encode(Options()).write(to:url,options:.atomic)
   }
  }
 }catch{NSAlert(error:error).runModal()}
}

func settings()->NSMenu {
 let m=NSMenu()
 let a=m.sub(L("外观","Appearance"))
 for (key,name) in [("",L("跟随系统","System")),("NSAppearanceNameAqua",L("浅色","Light")),("NSAppearanceNameDarkAqua",L("深色","Dark"))] {
  a.item(name,(pref.string(forKey:"appearance") ?? "")==key){pref.set(key,forKey:"appearance");applyStyle()}
 }
 let sizes=m.sub(L("标签栏高度","Bar Height"))
 for n in [26,30,34,38,42] {sizes.item("\(n) pt",Int(height)==n){pref.set(n,forKey:"height");applyStyle()}}
 let op=m.sub(L("背景不透明度","Background Opacity"))
 for n in [50,65,80,90,100] {op.item("\(n)%",Int(pref.double(forKey:"opacity")*100)==n){pref.set(Double(n)/100,forKey:"opacity");applyStyle()}}
 m.item(L("粗体标题","Bold Titles"),pref.bool(forKey:"bold")){pref.set(!pref.bool(forKey:"bold"),forKey:"bold");applyStyle()}
 m.item(L("显示 Dock 角标","Show Dock Badges"),pref.bool(forKey:"badges")){pref.set(!pref.bool(forKey:"badges"),forKey:"badges");refreshBadges()}
 let delays=m.sub(L("合并预览延时","Grouping Delay"))
 for n in [0,150,300,500,1000]{delays.item("\(n) ms",Int(pref.double(forKey:"delay")*1000)==n){pref.set(Double(n)/1000,forKey:"delay")}}
 for (key,title) in [("auto",L("按应用自动分组","Auto-group by App")),("exclude",L("排除应用","Excluded Apps"))] {
  let submenu=m.sub(title)
  var apps=[String:String]()
  for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular {
   if let id=a.bundleIdentifier {apps[id]=a.localizedName ?? id}
  }
  let ids=pref.stringArray(forKey:key) ?? []
  for id in ids where apps[id]==nil {apps[id]=id}
  for (id,name) in apps.sorted(by:{$0.value<$1.value}){
   submenu.item(name,ids.contains(id)){
    pref.set(ids.contains(id) ? ids.filter{$0 != id}:ids+[id],forKey:key)
    if key=="exclude" && !ids.contains(id) {for g in groups {for t in g.tabs where t.bundle==id {g.drop(t)}}}
   }
  }
 }
 m.item(L("启动时恢复分组","Restore on Launch"),pref.bool(forKey:"restore")){pref.set(!pref.bool(forKey:"restore"),forKey:"restore")}
 m.item(L("登录时启动","Launch at Login"),SMAppService.mainApp.status == .enabled){
  do {if SMAppService.mainApp.status == .enabled {try SMAppService.mainApp.unregister()}else{try SMAppService.mainApp.register()}}
  catch {NSAlert(error:error).runModal()}
 }
 m.line()
 m.item(L("导出设置…","Export Settings…")){transfer(false)}
 m.item(L("导入设置…","Import Settings…")){transfer(true)}
 return m
}
func guide(){
 let a=NSAlert()
 a.messageText=L("欢迎使用 TabNest","Welcome to TabNest")
 a.informativeText=L("""
 先在系统设置的「隐私与安全性 → 辅助功能」中允许 TabNest。请避免与其他窗口分组工具同时管理相同窗口。

 按住 Shift 拖动窗口标题栏，移到另一个窗口上，看到蓝色预览后松开。也可以从菜单栏选择「新建分组」。

 点击标签切换，拖动排序，拖出分组拆分。按住 Option 拖动标签可移动整组。右键管理，双击最大化。点击分屏按钮选择第二个窗口。
 ""","""
 Allow TabNest under System Settings → Privacy & Security → Accessibility. Avoid managing the same windows in two grouping utilities.

 Shift-drag a title bar over another window and release on the blue preview, or choose New Group from the menu bar.

 Click to switch, drag to reorder or pull out to detach. Option-drag moves the group. Right-click for options, double-click to maximize. Use the split button to pick a second window.
 """)
 a.addButton(withTitle:L("知道了","Got It"))
 a.addButton(withTitle:L("打开辅助功能设置","Open Accessibility Settings"))
 NSApp.activate(ignoringOtherApps:true)
 if a.runModal() == .alertSecondButtonReturn {permissions()}
}
func permissions(){
 NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
}
final class Controller:NSObject,NSApplicationDelegate,NSMenuDelegate {
 var status:NSStatusItem!,timer:Timer?,tick=0,trusted=false
 let drag=Drag()
 func applicationDidFinishLaunching(_ notification:Notification){
  status=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
  status.button?.image=NSImage(systemSymbolName:"rectangle.on.rectangle",accessibilityDescription:"TabNest")
  status.button?.toolTip="TabNest"
  let menu=NSMenu();menu.delegate=self;status.menu=menu
  applyStyle()
  timer=Timer.scheduledTimer(withTimeInterval:0.055,repeats:true){[weak self] _ in self?.poll()}
  if !pref.bool(forKey:"intro"){pref.set(true,forKey:"intro");guide()}
 }
 func applicationWillTerminate(_ notification:Notification){
  if trusted {storeList(groups.map{$0.saved},"session")}
 }
 func poll(){
  tick+=1
  if !trusted {
   guard tick%12==1,AXIsProcessTrusted() else{return}
   trusted=true
   if pref.bool(forKey:"restore"){restore(savedList("session"))}
  }
  if tick%40==0 && !AXIsProcessTrusted(){trusted=false;groups.forEach{$0.hide()};return}
  drag.poll()
  if !groups.isEmpty {
   if drag.down || tick%3==0 || tick%16==0 {
    let ids=visibleIDs()
    for g in groups {g.sync(ids,tick%16==0)}
   }
  }
  if tick%55==0 {
   if !groups.isEmpty {refreshBadges()}
   storeList(groups.map{$0.saved},"session")
   let auto=pref.stringArray(forKey:"auto") ?? []
   if !auto.isEmpty && !drag.down {
    let all=windows()
    for id in auto {
     let ts=all.filter{$0.bundle==id && owner($0)==nil}
     if let existing=groups.first(where:{!$0.locked && $0.tabs.allSatisfy{$0.bundle==id}}){ts.forEach{existing.add($0)}}
     else{makeGroup(ts)}
    }
   }
  }
 }
 func menuNeedsUpdate(_ menu:NSMenu){
  menu.removeAllItems()
  if AXIsProcessTrusted(){
   let all=windows(),free=all.filter{owner($0)==nil}
   let create=menu.sub(L("新建分组","New Group"))
   if free.count<2 {create.addItem(withTitle:L("需要两个未分组的窗口","Open two ungrouped windows"),action:nil,keyEquivalent:"")}
   else {
    create.item(L("全部未分组窗口","All Ungrouped Windows")){makeGroup(free)}
    for (name,ts) in Dictionary(grouping:free,by:{$0.name}) where ts.count>1 {create.item(name+" (\(ts.count))"){makeGroup(ts)}}
    create.line()
    for t in free {
     let sub=create.sub(String((t.name+" · "+t.label).prefix(60)))
     candidates(sub,free.filter{$0 !== t}){other in makeGroup([t,other])}
    }
   }
   menu.line()
   for g in groups {
    let sub=menu.sub(String(g.label.prefix(60)))
    candidates(sub,g.tabs){g.select($0)}
    sub.line();sub.item(L("分组管理","Manage Group")){}.submenu=g.menu(nil)
   }
   if !groups.isEmpty {menu.item(L("解散全部未锁定分组","Dissolve Unlocked Groups")){for g in groups where !g.locked {g.dissolve()}}}
   let presets=savedList("presets")
   if !presets.isEmpty {
    let sub=menu.sub(L("已保存分组","Saved Groups"))
    for s in presets {
     let actions=sub.sub(s.name)
     actions.item(L("恢复","Restore")){restore([s],true)}
     actions.item(L("删除此记录","Forget")){storeList(presets.filter{$0.name != s.name},"presets")}
    }
   }
  }else{menu.item(L("允许辅助功能…","Allow Accessibility…")){permissions()}}
  menu.line()
  menu.item(L("设置","Settings")){}.submenu=settings()
  menu.item(L("使用指南","Quick Guide")){guide()}
  menu.item(L("退出 TabNest","Quit TabNest")){NSApp.terminate(nil)}
 }
}
pref.register(defaults:["height":30,"opacity":0.9,"delay":0.15,"restore":true])
let app=NSApplication.shared
app.setActivationPolicy(.accessory)
let controller=Controller()
app.delegate=controller
app.run()

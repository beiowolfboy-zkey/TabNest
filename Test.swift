func waitUI(_ seconds:Double=0.35){RunLoop.current.run(until:Date().addingTimeInterval(seconds))}
if CommandLine.arguments.count>1 {
 let w=NSWindow(contentRect:CGRect(x:140,y:150,width:450,height:300),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
 w.title=CommandLine.arguments[1]
 w.makeKeyAndOrderFront(nil)
 app.activate(ignoringOtherApps:true)
 Timer.scheduledTimer(withTimeInterval:18,repeats:false){_ in exit(0)}
 app.run()
}
func test() throws -> Bool {
 print("AX:",AXIsProcessTrusted(),"ID:",windowIDProc != nil)
 guard AXIsProcessTrusted() else{return false}
 let procs=[Process(),Process()]
 defer{for p in procs where p.isRunning {p.terminate()}}
 for (i,p) in procs.enumerated(){
  p.executableURL=URL(fileURLWithPath:"build/Helper\(i)")
  p.arguments=["TabNest Test \(i)"];try p.run()
 }
 waitUI(1.5)
 let ts=procs.flatMap{windows($0.processIdentifier)}
 print("found",ts.count,ts.map{$0.id})
 guard ts.count==2 else{return false}
 let g=Group(ts,CGRect(x:120,y:130,width:760,height:420))
 g.select(ts[1]);waitUI()
 print("group",ts.map{$0.frame!},g.bar.frame,g.bar.isVisible)
 guard ts.allSatisfy({$0.frame==g.rect}),g.bar.isVisible else{return false}
 let ids=visibleIDs().filter{$0==ts[0].id || $0==ts[1].id}
 print("front",ids)
 guard ids.first==ts[1].id else{return false}
 g.select(ts[0]);waitUI()
 guard visibleIDs().first(where:{$0==ts[0].id || $0==ts[1].id})==ts[0].id else{return false}
 let f=g.rect.insetBy(dx:20,dy:15)
 ts[0].place(f);waitUI();g.sync(visibleIDs(),true);waitUI()
 print("resize",ts.map{$0.frame!})
 guard ts.allSatisfy({$0.frame==f}) else{return false}
 g.second=ts[1];g.layout();waitUI()
 print("split",ts.map{$0.frame!})
 guard ts[0].frame!.maxX+6==ts[1].frame!.minX else{return false}
 g.vertical=true;g.layout();waitUI()
 print("vertical",ts.map{$0.frame!})
 guard ts[1].frame!.maxY+6==ts[0].frame!.minY else{return false}
 let data=try JSONEncoder().encode(g.saved)
 let saved=try JSONDecoder().decode(Saved.self,from:data)
 g.dissolve();waitUI()
 print("end",groups.count,saved.tabs.count,ts.map{$0.frame!},f)
 return groups.isEmpty && saved.tabs.count==2 && ts.allSatisfy{$0.frame==f}
}
let ok=try test()
print(ok ? "PASS":"FAIL")
exit(ok ? 0:1)

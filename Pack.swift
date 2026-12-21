import Foundation
func chunk(_ type:String, _ payload:Data)->Data {
 var n=UInt32(payload.count+8).bigEndian
 return Data(type.utf8)+Data(bytes:&n,count:4)+payload
}
var data=Data()
for (id,name) in zip(["icp4","icp5","icp6","ic07","ic08","ic09","ic10","ic11","ic12","ic13","ic14"],["16x16","32x32","32x32@2x","128x128","256x256","512x512","512x512@2x","16x16@2x","32x32@2x","128x128@2x","256x256@2x"]){
 data += chunk(id,try Data(contentsOf:URL(fileURLWithPath:"build/TabNest.iconset/icon_\(name).png")))
}
try chunk("icns",data).write(to:URL(fileURLWithPath:"build/TabNest.icns"))

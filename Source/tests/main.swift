import Foundation
import CoreGraphics

var count=0
func expect(_ ok:Bool, _ title:String) {
    if !ok { print("FAIL "+title); exit(1) }
    count += 1
    print("OK "+title)
}
let fm=FileManager.default
let root=URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true).appendingPathComponent(UUID().uuidString,isDirectory:true)
let engine=Engine(gs:URL(fileURLWithPath:CommandLine.arguments[1]))
let job=Job()
let examples=root.appendingPathComponent("原稿 100%")
let sub=examples.appendingPathComponent("サブ")
try fm.createDirectory(at:sub,withIntermediateDirectories:true)
let sheet=examples.appendingPathComponent("図版 100% #1.EPS")
let header="""
%!PS-Adobe-3.0 EPSF-3.0
%%Creator: Adobe Illustrator Test
%%BoundingBox: -50 120 550 520
%%EndComments
-50 120 translate

"""
let multi=header+"""
0.75 0.28 0 0 setcmykcolor
100 310 68 0 360 arc fill
0.22 0.37 0.41 setrgbcolor
220 246 120 120 rectfill
0.85 0.28 0.15 setrgbcolor
430 245 moveto 500 375 lineto 570 245 lineto closepath fill
0.25 0.63 0.48 setrgbcolor
55 55 115 100 rectfill 79 162 70 10 rectfill
0.4 0.12 0.3 setrgbcolor
292 110 56 0 360 arc fill
0.9 0.65 0.16 setrgbcolor
448 64 110 93 rectfill
showpage
%%EOF
"""
try multi.write(to:sheet,atomically:true,encoding:.utf8)
let single=sub.appendingPathComponent("1.eps")
try (header.replacingOccurrences(of:"Adobe Illustrator",with:"Acme")+"0 setgray 85 92 250 108 rectfill\n%%EOF\n").write(to:single,atomically:true,encoding:.utf8)
expect(Inputs.illustrator(sheet) && !Inputs.illustrator(single),"Creator")
let collected=try Inputs.collect([examples,sheet],recursive:false)
expect(collected.map{$0.standardizedFileURL.path}==[sheet.standardizedFileURL.path],"folder, duplicates, mixed-case")
expect(try Inputs.collect([sheet,examples],recursive:true).count==2,"recursive")
let prepared=try engine.prepare(sheet,in:root,job:job)
let one=try engine.prepare(single,in:root,job:job)
var style=Style()
expect(style.size==40,"40 pt default")
func spans(_ counts:[Int], _ manual:[Int:String]=[:]) -> [String] {
    let plan=Numbering.plan(counts.enumerated().map{($0.element,manual[$0.offset] ?? "")})
    expect(plan.allSatisfy{$0.issue == nil},"valid batch \(counts)")
    return zip(counts,plan).map{$0.1.numbers.span($0.0)}
}
expect(spans([12,12,12]) == ["01〜12","21〜32","41〜52"],"example")
expect(spans([20,21,9]) == ["01〜20","21〜41","51〜59"],"boundary 20 and 21")
expect(spans([21,12,12]) == ["01〜21","31〜42","51〜62"],"first file over 20")
expect(spans([90,1]) == ["01〜90","91"],"90 boundary")
expect(spans([91,12]) == ["001〜091","101〜112"],"91 boundary")
expect(spans([100,4]) == ["001〜100","101〜104"],"100 boundary")
expect(spans([106,14]) == ["001〜106","111〜124"],"over 100")
expect(spans([12,12,12,12,12,12]) == ["001〜012","021〜032","041〜052","061〜072","081〜092","101〜112"],"global padding")
expect(spans([10,0,1,11]) == ["01〜10","番号なし","11","21〜31"],"empty sheets")
expect(spans([12,12,12],[0:"００７",1:"40"]) == ["07〜18","40〜51","61〜72"],"per-file overrides")
expect(spans([2,10],[1:"91"]) == ["001〜002","091〜100"],"manual start crosses 100")
expect(spans([10,10],[0:"51",1:"1"]) == ["51〜60","01〜10"],"nonoverlapping manual starts")
expect(spans([11,5],[1:"1001"]) == ["0001〜0011","1001〜1005"],"same width above 999")
for value in ["-1","0","12","0009","NaN","2.5","100000000000000000000"] {
    let plan=Numbering.plan([(12,""),(12,value)])
    expect(plan[1].issue != nil && plan[1].numbers.start == 21, "reject invalid or overlapping start \(value)")
}
let distant=Numbering.plan([(12,""),(12,"51"),(30,"9")])
expect(distant[2].issue != nil,"non-adjacent collision")
for last in 1...300 {
    let pair=Numbering.plan([(last,""),(1,"")])
    let first=pair[1].numbers.start
    if (first-1)%10 != 0 || first <= last || first-last > 10 {expect(false,"automatic rounding")}
}
expect(true,"no repeats across 300 different preceding counts")
let points=prepared.positions(style)
print(points)
expect(prepared.map.page == CGSize(width:600,height:400),"offset EPS crop")
expect(points.count==6,"6 figures, small gap merged")
expect(abs(points[0].y-points[2].y)<0.01 && abs(points[3].y-points[5].y)<0.01,"row alignment")
expect(Mark(19,Numbering(start:81,width:3),at:.zero,page:prepared.map.page,size:style.size).text=="100","three digits")
expect(points[0].x<points[1].x && points[1].x<points[2].x && points[0].y<points[3].y && points[3].x<points[4].x,"reading order")
style.rtl=true
expect(prepared.positions(style)[0].x>points[0].x,"right to left")
expect(one.positions(style).isEmpty,"single figure skipped")
expect(prepared.map.components(.tight).count==7,"spacing adjustment")
let plain=try engine.export(prepared,points:[],style:style,copyEPS:true,directory:nil,job:job)
expect(plain.count==1 && fm.contentsEqual(atPath:plain[0].path,andPath:prepared.preview.path),"unmarked PDF")
let repeated=try engine.export(prepared,points:[],style:style,copyEPS:false,directory:nil,job:job)
expect(repeated[0].lastPathComponent.hasSuffix(" (2).pdf"),"name collision")
let both=try engine.export(prepared,points:points,style:style,copyEPS:true,directory:nil,job:job)
expect(both.count==2 && both[1].pathExtension=="eps","PDF and EPS")
let back=try engine.prepare(both[1],in:root,job:job)
expect(back.map.page==prepared.map.page,"round trip size")
let roundtrip=root.appendingPathComponent("roundtrip.pdf")
try fm.copyItem(at:back.preview,to:roundtrip)
let scanned=try Inputs.collect([examples],recursive:true).map{$0.standardizedFileURL.path}
let expectedPaths=Set([single.standardizedFileURL.path,sheet.standardizedFileURL.path])
if Set(scanned) != expectedPaths {
    print("expected",expectedPaths)
    print("got",scanned)
    print("second",try Inputs.collect([examples],recursive:true))
}
expect(Set(scanned)==expectedPaths,"skip generated EPS during scan")
expect(try String(contentsOf:sheet,encoding:.utf8)==multi,"EPS untouched")
let small=try engine.export(one,points:[CGPoint(x:-7,y:600)],style:style,copyEPS:false,directory:root,job:job)
expect(small.count==1 && small[0].deletingLastPathComponent().path==root.path,"manual label without showpage, chosen folder")
for plate in Plate.allCases {
    style.plate=plate
    let custom=try engine.export(prepared,points:[.zero,CGPoint(x:600,y:400)],style:style,copyEPS:false,directory:sub,job:job)
    expect(custom.count==1,plate.rawValue)
}
let bad=root.appendingPathComponent("bad.eps")
try (header+"xxx_bad_command\n").write(to:bad,atomically:true,encoding:.utf8)
do { _=try engine.prepare(bad,in:root,job:job);expect(false,"malformed") } catch {expect(true,"malformed")}
let token=Job()
token.cancel()
do { _=try engine.prepare(sheet,in:root,job:token);expect(false,"stopped") } catch is CancellationError {expect(true,"stopped")}
let loop=root.appendingPathComponent("loop.eps")
try (header+"{} loop\n").write(to:loop,atomically:true,encoding:.utf8)
let asyncJob=Job()
DispatchQueue.global().asyncAfter(deadline:.now()+0.25){asyncJob.cancel()}
do { _=try engine.prepare(loop,in:root,job:asyncJob);expect(false,"interruption") } catch is CancellationError {expect(true,"interruption")}
if CommandLine.arguments.count>3 && fm.fileExists(atPath:CommandLine.arguments[3]) {
    let ai=try engine.prepare(URL(fileURLWithPath:CommandLine.arguments[3]),in:root,job:job)
    print("tiger components",ai.map.components(.standard))
    expect(ai.positions(style).isEmpty,"Illustrator tiger")
    _=try engine.export(ai,points:[CGPoint(x:27,y:19)],style:style,copyEPS:true,directory:root,job:job)
}
print("passed \(count)")
print(root.path)

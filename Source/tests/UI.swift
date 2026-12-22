import AppKit
import PDFKit
import SwiftUI

func findView<T:NSView>(_ parent:NSView,_ kind:T.Type)->T? {
    if let view=parent as? T {return view}
    for child in parent.subviews { if let v=findView(child,kind){return v} }
    return nil
}
func testUI(_ model:Workspace,window:NSWindow) {
    let src=URL(fileURLWithPath:CommandLine.arguments[2])
    let dest=URL(fileURLWithPath:CommandLine.arguments[3],isDirectory:true)
    func check(_ required:Bool,_ title:String) {
        print(required ? "ok" : "FAILED",title)
        if !required {model.cleanup();exit(2)}
    }
    func snapshot(_ name:String){
        let view=window.contentView!
        view.layoutSubtreeIfNeeded()
        let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:rep)
        try! rep.representation(using:.png,properties:[:])!.write(to:dest.appendingPathComponent(name+".png"))
        print(view.bounds)
    }
    func after(_ block:@escaping ()->Void) {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.55){
            if model.busy {after(block)} else {block()}
        }
    }
    func testLargeBatch() {
        model.remove(all:true)
        let sizes=[(7,3),(6,5),(8,4),(4,3)]
        var sources=[URL]()
        for (index,size) in sizes.enumerated() {
            let (cols,rows)=size
            let data="""
            %!PS-Adobe-3.0 EPSF-3.0
            %%Creator: Adobe Illustrator Test
            %%BoundingBox: 0 0 \(cols*240) \(rows*260)
            %%EndComments
            0.07 0.50 0.56 setrgbcolor
            0 1 \(rows-1) { /row exch def
              0 1 \(cols-1) { /col exch def
                120 col 240 mul add 165 row 260 mul add 72 0 360 arc fill
              } for
            } for
            showpage
            %%EOF
            """
            let file=dest.appendingPathComponent("Large\(index+1).eps")
            try! data.write(to:file,atomically:true,encoding:.utf8)
            sources.append(file)
        }
        model.add(sources)
        after {
            let ranges=["001〜021","031〜060","061〜092","101〜112"]
            check(model.sheets.map{$0.numberRange}==ranges,"21, 30, 32 and 12 marks")
            snapshot("large")
            guard let display=findView(window.contentView!,DrawingView.self) else {check(false,"numbering preview");return}
            check(display.marks.first?.text=="001" && display.marks.last?.text=="021","first preview padded")
            let last=model.sheets[3].id
            model.selection=last
            model.setStart("92",for:last)
            check(model.issueText != nil && model.sheets.map{$0.numberRange}==ranges,"collision preview")
            model.save()
            check(!model.busy && model.outputs.isEmpty,"invalid export blocked")
            after {
                snapshot("conflict")
                model.setStart("201",for:last)
                check(model.issueText==nil && model.sheets[3].numberRange=="201〜212","custom start")
                model.setStart("",for:last)
                check(model.sheets.map{$0.numberRange}==ranges,"restore auto numbering")
                model.save()
                after {
                    check(model.outputs.count==8,"large batch PDFs and EPS copies")
                    var all=Set<String>()
                    for (i,sheet) in model.sheets.enumerated() {
                        let doc=PDFDocument(url:sheet.output[0])!
                        let labels=doc.string!.split(whereSeparator:{$0.isWhitespace}).map{String($0)}
                        let start=[1,31,61,101][i]
                        let expected=(0..<sheet.edit.points.count).map{String(format:"%03d",start+$0)}
                        check(labels.sorted()==expected.sorted(),"three digits throughout \(sheet.name)")
                        all.formUnion(labels)
                    }
                    check(all.count==95,"95 distinct labels")
                    model.selection=last
                    model.remove()
                    check(model.sheets.map{$0.numberRange}==["01〜21","31〜60","61〜92"],"return to two digits")
                    model.setStart("５",for:model.sheets[0].id)
                    model.setStart("110",for:model.sheets[2].id)
                    check(model.sheets.map{$0.numberRange}==["005〜025","031〜060","110〜141"],"manual and auto mixed")
                    let manual=dest.appendingPathComponent("manual")
                    try! FileManager.default.createDirectory(at:manual,withIntermediateDirectories:true)
                    model.destination=manual
                    model.save()
                    after {
                        check(model.outputs.count==6,"manual batch exported")
                        model.cleanup();exit(0)
                    }
                }
            }
        }
    }
    func testBatch() {
        let data="""
        %!PS-Adobe-3.0 EPSF-3.0
        %%Creator: Adobe Illustrator Test
        %%BoundingBox: 0 0 960 780
        %%EndComments
        0.07 0.50 0.56 setrgbcolor
        0 1 2 { /row exch def
          0 1 3 { /col exch def
            120 col 240 mul add 165 row 260 mul add 72 0 360 arc fill
          } for
        } for
        showpage
        %%EOF
        """
        let sources=(1...3).map{dest.appendingPathComponent("Batch\($0).eps")}
        for url in sources {try! data.write(to:url,atomically:true,encoding:.utf8)}
        model.add(sources)
        after {
            check(model.style.size==40 && model.ready==3,"three inputs, 40 pt")
            check(model.sheets.map{$0.numberRange} == ["01〜12","21〜32","41〜52"],"preview ranges")
            model.selection=model.sheets[1].id
            after {
                snapshot("batch")
                guard let display=findView(window.contentView!,DrawingView.self) else {check(false,"batch preview");return}
                check(display.marks.map{$0.text} == (21...32).map{String($0)} && display.marks.allSatisfy{$0.font==40}, "second preview")
                model.save()
                after {
                    check(model.outputs.count==6,"three PDFs, three EPS files")
                    for (index,sheet) in model.sheets.enumerated() {
                        let doc=PDFDocument(url:sheet.output[0])!
                        let actual=doc.string!.split(whereSeparator:{$0.isWhitespace}).map{String($0)}
                        let expected=(1...12).map{String(format:"%02d",index*20+$0)}
                        check(actual.sorted()==expected.sorted(), "PDF labels \(sheet.name)")
                    }
                    let pt=model.selected!.edit.points.first!
                    model.update([pt],id:model.selected!.id)
                    check(model.selected?.numberRange=="21" && model.sheets[2].numberRange=="31〜42","starts recalculate after deleting marks")
                    model.selection=model.sheets[0].id
                    model.remove()
                    check(model.sheets.map{$0.numberRange}==["01","11〜22"] && model.sheets[0].edit.points==[pt],"remove and reindex")
                    model.add([sources[0]])
                    after {
                        check(model.sheets.map{$0.numberRange}==["01","11〜22","31〜42"],"append and renumber")
                        testLargeBatch()
                    }
                }
            }
        }
    }
    after {
        snapshot("empty")
        model.number=true;model.copyEPS=true;model.destination=dest
        model.add([src])
        after {
            check(model.ready==1 && model.marked==1,"preview")
            check(model.selected?.edit.points.count==6,"detected")
            snapshot("loaded")
            guard let v=findView(window.contentView!,DrawingView.self) else {check(false,"native drawing surface");return}
            func event(_ type:NSEvent.EventType,_ x:CGFloat,_ y:CGFloat)->NSEvent {
                let point=v.convert(NSPoint(x:x*v.scale,y:y*v.scale),to:nil)
                return NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:0,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            }
            v.mouseDown(with:event(.leftMouseDown,380,213));v.mouseUp(with:event(.leftMouseUp,380,213))
            check(model.selected?.edit.points.count==7,"click")
            v.mouseDown(with:event(.leftMouseDown,380,213))
            v.mouseDragged(with:event(.leftMouseDragged,377,223))
            v.mouseUp(with:event(.leftMouseUp,377,223))
            check(abs(model.selected!.edit.points[6].x-377)<0.05,"drag")
            let swap=NSMenuItem();swap.tag=0;v.menuIndex=6;v.edit(swap)
            check(abs(model.selected!.edit.points[0].x-377)<0.05,"change order")
            swap.tag = -1;v.edit(swap)
            check(model.selected?.edit.points.count==6,"delete")
            model.undo()
            check(model.selected?.edit.points.count==7,"undo")
            model.automatic()
            check(model.selected?.edit.points.count==6,"automatic layout")
            window.setContentSize(NSSize(width:940,height:620))
            after {
                snapshot("compact")
                model.save()
                after {
                    print(model.message)
                    check(model.outputs.count==2,"export")
                    model.remove(all:true)
                    check(model.sheets.isEmpty,"clear")
                    testBatch()
                }
            }
        }
    }
}

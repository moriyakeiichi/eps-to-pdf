import AppKit
import SwiftUI

struct Paper: NSViewRepresentable {
    let prepared:Prepared
    let points:[CGPoint]
    let style:Style
    let editable:Bool
    let change:([CGPoint])->Void
    func makeNSView(context:Context) -> DrawingView {DrawingView(frame:.zero)}
    func updateNSView(_ view:DrawingView,context:Context) {
        if view.file != prepared.preview {
            view.file=prepared.preview
            view.pdf=CGPDFDocument(prepared.preview as CFURL)
            view.drag=nil
        }
        view.size=prepared.map.page; view.style=style; view.numbering=prepared.numbering
        view.points=points;view.editable=editable;view.change=change
        view.needsDisplay=true
        view.window?.invalidateCursorRects(for:view)
    }
}

final class DrawingView:NSView {
    var file:URL?
    var pdf:CGPDFDocument?
    var size=CGSize(width:1,height:1)
    var style=Style()
    var numbering=Numbering()
    var points=[CGPoint]()
    var editable=false
    var change:(([CGPoint])->Void)?
    var drag:(index:Int,point:CGPoint,anchor:CGPoint)?
    var menuIndex=0
    override var isFlipped:Bool {true}
    override var isOpaque:Bool {true}
    var scale:CGFloat { max(bounds.width/size.width,0.0001) }
    var marks:[Mark] {
        points.enumerated().map { Mark($0.offset,numbering,at:$0.element,page:size,size:style.size) }
    }
    override func resetCursorRects() {
        super.resetCursorRects()
        if editable {addCursorRect(visibleRect,cursor:.crosshair)}
    }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.white.setFill();bounds.fill()
        guard let ctx=NSGraphicsContext.current?.cgContext, let p=pdf?.page(at:1) else {return}
        ctx.saveGState()
        ctx.scaleBy(x:scale,y:scale)
        ctx.saveGState()
        ctx.translateBy(x:0,y:size.height);ctx.scaleBy(x:1,y:-1)
        let bbox=p.getBoxRect(.mediaBox)
        ctx.translateBy(x:-bbox.minX,y:-bbox.minY)
        ctx.drawPDFPage(p)
        ctx.restoreGState()
        for m in marks {
            let color:NSColor
            switch style.plate {
            case .charcoal: color = .black
            case .scarlet: color = .init(deviceCyan:0,magenta:0.89,yellow:0.84,black:0.07,alpha:1)
            case .paper: color = .white
            }
            color.setFill()
            NSBezierPath(roundedRect:m.rect,xRadius:m.radius,yRadius:m.radius).fill()
            let font=NSFont(name:"Helvetica-Bold",size:m.font) ?? NSFont.boldSystemFont(ofSize:m.font)
            let attributes:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:style.plate == .paper ? NSColor.black : NSColor.white]
            let text=m.text as NSString
            let textSize=text.size(withAttributes:attributes)
            text.draw(at:NSPoint(x:m.rect.midX-textSize.width/2,y:m.rect.midY-textSize.height/2),withAttributes:attributes)
        }
        ctx.restoreGState()
    }
    func location(_ e:NSEvent) -> CGPoint {
        let local=convert(e.locationInWindow,from:nil)
        return CGPoint(x:local.x/scale,y:local.y/scale)
    }
    func hit(_ p:CGPoint) -> Int? {
        let list=marks
        return list.indices.reversed().first{list[$0].rect.insetBy(dx:-2/scale,dy:-2/scale).contains(p)}
    }
    override func mouseDown(with event:NSEvent) {
        guard editable else {return}
        let point=location(event)
        if event.modifierFlags.contains(.control) {rightMouseDown(with:event);return}
        if let i=hit(point) {
            if event.modifierFlags.contains(.option) {points.remove(at:i);change?(points);return}
            drag=(i,point,marks[i].center)
        } else {
            points.append(Mark(points.count,numbering,at:point,page:size,size:style.size).center)
            change?(points)
        }
        needsDisplay=true
    }
    override func mouseDragged(with event:NSEvent) {
        guard editable,let d=drag,points.indices.contains(d.index) else {return}
        let p=location(event)
        let c=CGPoint(x:d.anchor.x+p.x-d.point.x,y:d.anchor.y+p.y-d.point.y)
        points[d.index]=Mark(d.index,numbering,at:c,page:size,size:style.size).center
        needsDisplay=true
    }
    override func mouseUp(with event:NSEvent) {
        if let d=drag,editable,points.indices.contains(d.index),points[d.index] != d.anchor {change?(points)}
        drag=nil
    }
    override func rightMouseDown(with event:NSEvent) {
        guard editable,let i=hit(location(event)) else {return}
        menuIndex=i
        let menu=NSMenu()
        func entry(_ title:String,_ tag:Int) {
            let item=menu.addItem(withTitle:title,action:#selector(edit(_:)),keyEquivalent:"")
            item.target=self; item.tag=tag
        }
        if i>0 {entry("先頭にする",0)}
        if i>1 {entry("ひとつ前へ",i-1)}
        if i+1<points.count {entry("ひとつ後へ",i+1)}
        if i+2<points.count {entry("最後にする",points.count-1)}
        if menu.items.count>0 {menu.addItem(.separator())}
        entry(marks[i].text+" を削除",-1)
        NSMenu.popUpContextMenu(menu,with:event,for:self)
    }
    @objc func edit(_ sender:NSMenuItem) {
        guard editable,points.indices.contains(menuIndex) else {return}
        let p=points.remove(at:menuIndex)
        if sender.tag>=0 {points.insert(p,at:min(sender.tag,points.count))}
        change?(points);needsDisplay=true
    }
}

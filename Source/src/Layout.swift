import Foundation
import CoreGraphics

struct Failure: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum Plate: String, CaseIterable {
    case charcoal = "黒地に白", scarlet = "赤地に白", paper = "白地に黒"
}
enum Position: String, CaseIterable {
    case below = "下中央", left = "左上", right = "右上"
}
enum Spacing: String, CaseIterable {
    case tight = "狭い", standard = "標準", loose = "広い"
    var radius: Int { switch self { case .tight: return 1; case .standard: return 4; case .loose: return 9 } }
}
struct Style {
    var size: CGFloat = 40
    var plate: Plate = .charcoal
    var position: Position = .below
    var rtl = false
    var spacing: Spacing = .standard
}

// Compute all starts first. Only then can the first file know how many digits it needs.
struct Numbering: Equatable {
    var start = 1
    var width = 2

    func label(_ index: Int) -> String {
        let value = String(start + index)
        return String(repeating: "0", count: max(0, width - value.count)) + value
    }
    func span(_ count: Int) -> String {
        if count == 0 { return "番号なし" }
        if count == 1 { return label(0) }
        return label(0) + "〜" + label(count-1)
    }

    struct Assignment {
        var numbers = Numbering()
        var issue: String?
    }

    static func plan(_ inputs: [(count: Int, requested: String)]) -> [Assignment] {
        var highest = 0
        var used = [(range: ClosedRange<Int>, row: Int)]()
        var plans = [Assignment]()
        for (row, item) in inputs.enumerated() {
            // Use the first number of the next group of ten. Empty sheets use no numbers.
            let automatic = ((highest + 9) / 10) * 10 + 1
            var result = Assignment(numbers: Numbering(start: automatic))
            let text = item.requested.trimmingCharacters(in: .whitespacesAndNewlines)
            if item.count > 0 {
                if !text.isEmpty {
                    let raw = text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text
                    if raw.utf8.allSatisfy({ (48...57).contains($0) }), let first = Int(raw),
                       first > 0, first <= Int.max/2 {
                        let proposed = first...(first + item.count - 1)
                        if let other = used.first(where: { $0.range.overlaps(proposed) }) {
                            let common = proposed.clamped(to: other.range)
                            let duplicate = common.lowerBound == common.upperBound
                                ? String(common.lowerBound) : "\(common.lowerBound)〜\(common.upperBound)"
                            result.issue = "\(other.row+1)件目と番号 \(duplicate) が重複します。"
                        } else {
                            result.numbers.start = first
                        }
                    } else {
                        result.issue = "開始番号には1以上の整数を入力してください。"
                    }
                }
                // A rejected request keeps a non-overlapping preview, but cannot be exported.
                let first = result.numbers.start
                let end = first + item.count - 1
                used.append((first...end, row))
                highest = max(highest, end)
            }
            plans.append(result)
        }
        let width = max(2, String(highest).count)
        for i in plans.indices { plans[i].numbers.width = width }
        return plans
    }
}

// Page coordinates: points from the top left, independent of the screen zoom.
struct Mark {
    let text: String
    let rect: CGRect
    let font: CGFloat
    var center: CGPoint { CGPoint(x:rect.midX, y:rect.midY) }
    var radius: CGFloat { font * 0.24 }
    init(_ index: Int, _ numbering: Numbering, at point: CGPoint, page: CGSize, size: CGFloat) {
        let digits = numbering.label(index)
        text = digits
        let ratio = CGFloat(digits.count) * 0.556 + 0.72
        let f = min(size, page.width * 0.97 / ratio, page.height * 0.97 / 1.38)
        font = f
        let w = ratio * f, h = 1.38 * f
        let inset = min(f * 0.12, min(page.width, page.height) * 0.01)
        rect = CGRect(x: max(inset, min(page.width - w - inset, point.x - w/2)),
                      y: max(inset, min(page.height - h - inset, point.y - h/2)), width:w, height:h)
    }
}

// Low-resolution ink map, never used for output. One cell = a 3x3 pixel tile.
struct InkMap {
    let page: CGSize
    let w: Int, h: Int
    let cells: [UInt8]
    init(pdf: URL) throws {
        guard let doc = CGPDFDocument(pdf as CFURL), doc.numberOfPages == 1, let p = doc.page(at:1)
        else { throw Failure("1ページのPDFを作成できませんでした。EPSの形式をご確認ください。") }
        let media = p.getBoxRect(.mediaBox)
        guard media.width.isFinite && media.height.isFinite && media.width >= 1 && media.height >= 1,
              p.rotationAngle == 0 else { throw Failure("用紙サイズまたは回転が想定外です。") }
        page = media.size
        let factor = 480 / max(media.width, media.height)
        let cols = max(1, Int((media.width * factor).rounded()))
        let rows = max(1, Int((media.height * factor).rounded()))
        w = cols; h = rows
        let xres = cols*3, yres = rows*3
        guard let ctx = CGContext(data:nil, width:xres, height:yres, bitsPerComponent:8, bytesPerRow:xres*4,
                                  space:CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let ptr = ctx.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure("プレビューの作成に失敗しました。") }
        ctx.setFillColor(gray:1, alpha:1)
        ctx.fill(CGRect(x:0,y:0,width:xres,height:yres))
        ctx.scaleBy(x:CGFloat(xres)/media.width, y:CGFloat(yres)/media.height)
        ctx.translateBy(x:-media.minX, y:-media.minY)
        ctx.drawPDFPage(p)
        var mask = [UInt8](repeating:0, count:cols*rows)
        for y in 0..<yres {
            for x in 0..<xres {
                let i = (y*xres+x)*4
                if min(ptr[i], ptr[i+1], ptr[i+2]) < 246 { mask[(y/3)*cols+(x/3)] += 1 }
            }
        }
        cells = mask
    }
    func components(_ spacing: Spacing) -> [CGRect] {
        // Bridge narrow gaps in two passes. Measure bounds only on the original ink.
        let r = spacing.radius
        var mid = [Bool](repeating:false, count:cells.count), filled = mid
        for y in 0..<h {
            var last = -2*r-2
            for x in 0..<(w+r) {
                if x < w, cells[y*w+x] != 0 { last = x }
                if x >= r && x-last <= 2*r { mid[y*w+x-r] = true }
            }
        }
        for x in 0..<w {
            var last = -2*r-2
            for y in 0..<(h+r) {
                if y < h, mid[y*w+x] { last = y }
                if y >= r && y-last <= 2*r { filled[(y-r)*w+x] = true }
            }
        }
        var raw = [(CGRect,Int)]()
        let dx = page.width/CGFloat(w), dy = page.height/CGFloat(h)
        var stack = [Int]()
        for first in filled.indices where filled[first] {
            stack.append(first); filled[first] = false
            var x0=w, y0=h, x1=0, y1=0, n=0
            while let i = stack.popLast() {
                let x=i%w, y=i/w
                if cells[i] > 0 {
                    x0=min(x,x0); x1=max(x,x1); y0=min(y,y0); y1=max(y,y1)
                    n += Int(cells[i])
                }
                if x>0 && filled[i-1] { stack.append(i-1); filled[i-1]=false }
                if x+1<w && filled[i+1] { stack.append(i+1); filled[i+1]=false }
                if y>0 && filled[i-w] { stack.append(i-w); filled[i-w]=false }
                if y+1<h && filled[i+w] { stack.append(i+w); filled[i+w]=false }
            }
            if n >= 15 && max(x1-x0,y1-y0) >= 4 {
                raw.append((CGRect(x:CGFloat(x0)*dx, y:CGFloat(y0)*dy, width:CGFloat(x1-x0+1)*dx, height:CGFloat(y1-y0+1)*dy), n))
            }
        }
        let cutoff = (raw.map{$0.1}.max() ?? 0) / 300
        let candidates = raw.filter{$0.1>=cutoff}.map{$0.0}.sorted{$0.width*$0.height > $1.width*$1.height}
        var figures = [CGRect]()
        for box in candidates {
            if figures.contains(where: { other in
                let shared = other.intersection(box)
                return !shared.isNull && shared.width*shared.height > box.width*box.height*0.84
            }) { continue }
            figures.append(box)
            if figures.count > 250 { return [] } // likely text or very fine pieces
        }
        return figures
    }
    func density(_ box: CGRect) -> CGFloat {
        let x0=max(0,Int(box.minX*CGFloat(w)/page.width)), y0=max(0,Int(box.minY*CGFloat(h)/page.height))
        let x1=min(w,Int(ceil(box.maxX*CGFloat(w)/page.width))), y1=min(h,Int(ceil(box.maxY*CGFloat(h)/page.height)))
        guard x1>x0 && y1>y0 else { return 0 }
        var sum=0
        for y in y0..<y1 { for x in x0..<x1 { sum += Int(cells[y*w+x]) } }
        return CGFloat(sum) / CGFloat((x1-x0)*(y1-y0)*9)
    }
    static func readingOrder(_ boxes: [CGRect], rtl: Bool) -> [CGRect] {
        var rest = boxes.sorted{ $0.minY == $1.minY ? $0.minX < $1.minX : $0.minY < $1.minY }
        var result = [CGRect]()
        while !rest.isEmpty {
            let first = rest.removeFirst()
            var row = [first]
            rest.removeAll { b in
                let overlap = min(first.maxY,b.maxY) - max(first.minY,b.minY)
                if overlap >= 0.45 * min(first.height,b.height) { row.append(b); return true }
                return false
            }
            result += row.sorted{rtl ? $0.midX > $1.midX : $0.midX < $1.midX}
        }
        return result
    }
    func positions(_ style: Style, numbering: Numbering) -> [CGPoint] {
        let boxes = Self.readingOrder(components(style.spacing), rtl:style.rtl)
        guard boxes.count > 1 else { return [] }
        var laid = [CGRect]()
        for (i,b) in boxes.enumerated() {
            let m = Mark(i, numbering, at:.zero, page:page,size:style.size)
            let u=m.rect.width/2, v=m.rect.height/2, gap=m.font*0.22
            let bottom = CGPoint(x:b.midX, y:b.maxY+gap+v)
            let left = CGPoint(x:b.minX+u, y:b.minY-gap-v)
            let right = CGPoint(x:b.maxX-u, y:b.minY-gap-v)
            let insideL = CGPoint(x:b.minX+u+gap, y:b.minY+gap+v)
            let insideR = CGPoint(x:b.maxX-u-gap, y:b.minY+gap+v)
            let low = CGPoint(x:b.midX, y:b.maxY-gap-v)
            let top = CGPoint(x:b.midX, y:b.minY-gap-v)
            let options: [CGPoint]
            switch style.position {
            case .below: options = [bottom,low,top,insideL,insideR]
            case .left: options = [left,insideL,CGPoint(x:b.minX-gap-u,y:insideL.y),right,insideR,bottom]
            case .right: options = [right,insideR,CGPoint(x:b.maxX+gap+u,y:insideR.y),left,insideL,bottom]
            }
            var best = m.rect, bestCost = CGFloat.infinity
            for (rank,point) in options.enumerated() {
                let rect = Mark(i,numbering,at:point,page:page,size:style.size).rect
                let padded = rect.insetBy(dx:-gap/2,dy:-gap/2)
                let clash = laid.contains{$0.intersects(padded)}
                let cost = density(padded) + CGFloat(rank)*0.042 + (clash ? 10 : 0)
                if cost < bestCost { bestCost=cost; best=rect }
            }
            laid.append(best)
        }
        // Align nearby baselines only if doing so keeps all plates clear of ink.
        if style.position == .below {
            var start=0
            while start < laid.count {
                var end=start+1, y=laid[start].midY
                while end < laid.count, abs(laid[end].midY-laid[start].midY) <= style.size*0.92,
                      (style.rtl ? laid[end-1].midX > laid[end].midX : laid[end-1].midX < laid[end].midX) {
                    y=max(y,laid[end].midY); end += 1
                }
                if end-start > 1 {
                    let proposed=laid[start..<end].map{$0.offsetBy(dx:0,dy:y-$0.midY)}
                    if proposed.allSatisfy({ box in density(box)<0.003 &&
                        !laid.indices.contains(where:{ i in !(start..<end).contains(i) && laid[i].intersects(box) })
                    }) {
                        laid.replaceSubrange(start..<end,with:proposed)
                    }
                }
                start=end
            }
        }
        return laid.map{CGPoint(x:$0.midX,y:$0.midY)}
    }
}

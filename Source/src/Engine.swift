import Foundation
import CoreGraphics
import Darwin

enum Inputs {
    static func collect(_ urls:[URL], recursive:Bool) throws -> [URL] {
        let fm = FileManager.default
        var result = [URL](), seen = Set<URL>()
        func append(_ url:URL, scanning: Bool) {
            guard ["eps","epsf"].contains(url.pathExtension.lowercased()) else {return}
            if scanning, let h = try? FileHandle(forReadingFrom:url) {
                defer {try? h.close()}
                let prefix = (try? h.read(upToCount:128)) ?? Data()
                if String(decoding:prefix,as:UTF8.self).contains("%%EPSNumberedCopy: true") {return}
            }
            if seen.insert(url.standardizedFileURL.resolvingSymlinksInPath()).inserted { result.append(url) }
        }
        for url in urls {
            let v = try url.resourceValues(forKeys:[.isDirectoryKey,.isRegularFileKey])
            if v.isDirectory == true {
                var flags:FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles,.skipsPackageDescendants]
                if !recursive {flags.insert(.skipsSubdirectoryDescendants)}
                var readError:Error?
                guard let items = fm.enumerator(at:url, includingPropertiesForKeys:[.isRegularFileKey],options:flags,
                    errorHandler:{_,error in readError=error; return false}) else {throw Failure("フォルダを開けません。")}
                var files = [URL]()
                for case let file as URL in items where ["eps","epsf"].contains(file.pathExtension.lowercased()) {
                    if try file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true {files.append(file)}
                }
                if let error = readError {throw error}
                for file in files.sorted(by:{$0.path.localizedStandardCompare($1.path) == .orderedAscending}) {
                    append(file, scanning:true)
                }
            } else if v.isRegularFile == true {append(url,scanning:false)}
        }
        return result
    }
    static func illustrator(_ url:URL) -> Bool {
        guard let h=try? FileHandle(forReadingFrom:url) else {return false}
        defer {try? h.close()}
        guard let data=try? h.read(upToCount:65536) else {return false}
        let hay = String(decoding:data,as:UTF8.self).lowercased()
        return hay.contains("adobe illustrator") || hay.contains("%%ai")
    }
}

struct Prepared {
    let input:URL, folder:URL, preview:URL, map:InkMap
    let warning:String?
    var numbering = Numbering()
    func positions(_ style:Style) -> [CGPoint] {
        map.positions(style, numbering:numbering)
    }
    func marks(_ points:[CGPoint], _ style:Style) -> [Mark] {
        points.enumerated().map{Mark($0.offset,numbering,at:$0.element,page:map.page,size:style.size)}
    }
}

final class Job {
    private let lock = NSLock()
    private var current:Process?
    private var stopped = false
    var cancelled:Bool { lock.lock(); defer{lock.unlock()}; return stopped }
    func check() throws { if cancelled {throw CancellationError()} }
    func cancel() {
        lock.lock(); stopped=true
        if let p=current, p.isRunning {p.terminate()}
        lock.unlock()
    }
    func run(_ p:Process) throws {
        lock.lock()
        if stopped { lock.unlock(); throw CancellationError() }
        do {try p.run()} catch {lock.unlock();throw error}
        current=p; lock.unlock()
        let start = ProcessInfo.processInfo.systemUptime
        var timedOut = false
        while p.isRunning {
            if ProcessInfo.processInfo.systemUptime-start > 180 {timedOut=true}
            if cancelled || timedOut {
                if p.isRunning { p.terminate() }
                Thread.sleep(forTimeInterval:0.15)
                if p.isRunning { kill(p.processIdentifier,SIGKILL) }
                break
            }
            Thread.sleep(forTimeInterval:0.025)
        }
        p.waitUntilExit()
        lock.lock(); current=nil; lock.unlock()
        try check()
        if timedOut {throw Failure("処理が3分を超えたため中断しました。")}
    }
}

struct Engine {
    let gs: URL
    let fm = FileManager.default
    // This hook is run after the EPS drawing and before the output page is closed.
    // initgraphics makes the origin independent of the EPS's lower-left corner.
    static func postscript(_ marks:[Mark], page:CGSize, plate:Plate) -> String {
        func f(_ number:CGFloat) -> String {String(format:"%.5f",locale:Locale(identifier:"en_US_POSIX"),Double(number))}
        var ps = """
        %!PS
        << /NeverEmbed [] >> setdistillerparams
        << /EndPage {
          exch pop 2 eq { false } {
            gsave initgraphics
            1 setlinejoin
        """ + "\n"
        let fg = plate == .paper ? "0 setgray" : "1 setgray"
        let bg = plate == .paper ? "1 setgray" : (plate == .scarlet ? "0 0.89 0.84 0.07 setcmykcolor" : "0 setgray")
        for mark in marks {
            let b=mark.rect, r=mark.radius
            let x=b.minX, y=page.height-b.maxY
            ps += """
            newpath
            \(f(x+r)) \(f(y+r)) \(f(r)) 180 270 arc
            \(f(b.maxX-r)) \(f(y+r)) \(f(r)) 270 360 arc
            \(f(b.maxX-r)) \(f(y+b.height-r)) \(f(r)) 0 90 arc
            \(f(x+r)) \(f(y+b.height-r)) \(f(r)) 90 180 arc closepath
            \(bg) fill
            \(fg) /Helvetica-Bold findfont \(f(mark.font)) scalefont setfont
            \(f(b.midX)) \(f(y+b.height/2-mark.font*0.35)) moveto
            (\(mark.text)) dup stringwidth pop -2 div 0 rmoveto show

            """
        }
        ps += """
            grestore (\\nEPSNumberingDone\\n) print flush true
          } ifelse
        } bind >> setpagedevice
        """
        return ps + "\n"
    }
    @discardableResult
    func convert(in dir:URL, to file:String, stamped:Bool=false, job:Job) throws -> String? {
        try job.check()
        let eps = file.hasSuffix(".eps")
        let out = dir.appendingPathComponent(file)
        if fm.fileExists(atPath:out.path) {try fm.removeItem(at:out)}
        let log=dir.appendingPathComponent("conversion.log")
        try Data().write(to:log)
        let sink=try FileHandle(forWritingTo:log)
        defer {try? sink.close()}
        let p=Process()
        p.currentDirectoryURL=dir
        p.executableURL=gs
        p.environment=["PATH":"/usr/bin:/bin", "TMPDIR":dir.path, "LC_ALL":"C"]
        var args=["-q","-dSAFER","-dBATCH","-dNOPAUSE","-dEPSCrop","-dAutoRotatePages=/None",
                  "-sDEVICE="+(eps ? "eps2write":"pdfwrite"),"-sOutputFile="+file]
        if !eps {args += ["-dCompatibilityLevel=1.7"]}
        if stamped {args += ["-f","labels.ps"]}
        p.arguments=args + ["-f","input.eps"]
        p.standardOutput=sink; p.standardError=sink; p.standardInput=FileHandle.nullDevice
        try job.run(p)
        let read = try FileHandle(forReadingFrom:log)
        defer {try? read.close()}
        let length=try read.seekToEnd()
        try read.seek(toOffset:length>65536 ? length-65536 : 0)
        let msg=String(decoding:try read.readToEnd() ?? Data(),as:UTF8.self)
        guard p.terminationStatus == 0, fm.fileExists(atPath:out.path) else {
            throw Failure("EPS変換エラー（\(p.terminationStatus)）\n"+String(msg.prefix(700)))
        }
        if stamped && !msg.contains("EPSNumberingDone") {throw Failure("番号を描画できなかったため保存しませんでした。")}
        if !eps {
            guard let pdf=CGPDFDocument(out as CFURL), pdf.numberOfPages == 1, pdf.page(at:1) != nil
            else {throw Failure("EPSから1ページのPDFを作成できませんでした。")}
        }
        return msg.split(separator:"\n").first(where:{ line in
            let l=line.lowercased()
            return l.contains("warning") || l.contains("substitut") || l.contains("can't find")
        }).map{String($0.prefix(220))}
    }
    func prepare(_ source:URL, in root:URL, job:Job) throws -> Prepared {
        try job.check()
        let dir=root.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        do {
            let input=dir.appendingPathComponent("input.eps")
            try fm.copyItem(at:source.resolvingSymlinksInPath(),to:input)
            let handle=try FileHandle(forReadingFrom:input)
            let head=try handle.read(upToCount:64) ?? Data(); try handle.close()
            guard head.starts(with:[0xc5,0xd0,0xd3,0xc6]) || head.starts(with:[37,33]) else {
                throw Failure("EPSのヘッダーが見つかりません。")
            }
            let warning=try convert(in:dir,to:"preview.pdf",job:job)
            let preview=dir.appendingPathComponent("preview.pdf")
            let map=try InkMap(pdf:preview)
            try job.check()
            return Prepared(input:source,folder:dir,preview:preview,map:map,warning:warning)
        } catch {try? fm.removeItem(at:dir);throw error}
    }
    // eps2write tightens the bounding box. Retain the same page as the PDF instead.
    func fixEPS(_ url: URL, size: CGSize) throws {
        let bytes=try Data(contentsOf:url,options:.mappedIfSafe)
        guard bytes.starts(with:[37,33]), let end=bytes.prefix(8192).range(of:Data("%%EndComments".utf8)) else {
            throw Failure("番号入りEPSを検証できませんでした。")
        }
        var lines=String(decoding:bytes[..<end.lowerBound],as:UTF8.self).components(separatedBy:"\n")
        guard let idx=lines.firstIndex(where:{$0.hasPrefix("%%BoundingBox:")}),
              let hi=lines.firstIndex(where:{$0.hasPrefix("%%HiResBoundingBox:")}) else {
            throw Failure("番号入りEPSの描画範囲が見つかりません。")
        }
        lines[idx]="%%BoundingBox: 0 0 \(Int(ceil(size.width))) \(Int(ceil(size.height)))"
        lines[hi]="%%HiResBoundingBox: 0 0 \(size.width) \(size.height)"
        lines.insert("%%EPSNumberedCopy: true",at:1)
        var data=Data(lines.joined(separator:"\n").utf8)
        data.append(bytes[end.lowerBound...])
        try data.write(to:url,options:.atomic)
    }
    func export(_ item:Prepared, points:[CGPoint], style:Style, copyEPS:Bool, directory:URL?, job:Job) throws -> [URL] {
        try job.check()
        let dir=item.folder, page=item.map.page
        let marks=item.marks(points,style)
        var sources=[item.preview]
        if !marks.isEmpty {
            try Self.postscript(marks,page:page,plate:style.plate).write(to:dir.appendingPathComponent("labels.ps"),atomically:true,encoding:.ascii)
            try convert(in:dir,to:"marked.pdf",stamped:true,job:job)
            let pdf=dir.appendingPathComponent("marked.pdf")
            guard let p=CGPDFDocument(pdf as CFURL)?.page(at:1), p.getBoxRect(.mediaBox).size == page
            else {throw Failure("番号付け後に用紙サイズが変わったため保存しませんでした。")}
            sources=[pdf]
            if copyEPS {
                try convert(in:dir,to:"marked.eps",stamped:true,job:job)
                let eps=dir.appendingPathComponent("marked.eps")
                try fixEPS(eps,size:page)
                sources.append(eps)
            }
        }
        try job.check()
        let target=directory ?? item.input.deletingLastPathComponent()
        let stem=item.input.deletingPathExtension().lastPathComponent + (marks.isEmpty ? "" : "_番号入り")
        var suffix=1
        var paths=[URL]()
        repeat {
            let filename=stem + (suffix==1 ? "" : " (\(suffix))")
            paths=sources.map{target.appendingPathComponent(filename+"."+$0.pathExtension)}
            suffix += 1
        } while paths.contains(where:{fm.fileExists(atPath:$0.path)})
        let staging=target.appendingPathComponent(".eps2pdf-"+UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:staging,withIntermediateDirectories:false)
        defer {try? fm.removeItem(at:staging)}
        var temporary=[URL]()
        for src in sources {
            let file=staging.appendingPathComponent(src.lastPathComponent)
            try fm.copyItem(at:src,to:file)
            temporary.append(file)
        }
        try job.check()
        var done=[URL]()
        do {
            for (tmp,dest) in zip(temporary,paths) {
                // Atomic publish, including when a different writer picked the same name.
                if renamex_np(tmp.path,dest.path,UInt32(RENAME_EXCL)) != 0 {
                    let code=errno
                    if code == ENOTSUP || code == EINVAL {try fm.moveItem(at:tmp,to:dest)}
                    else {throw NSError(domain:NSPOSIXErrorDomain,code:Int(code),userInfo:[NSFilePathErrorKey:dest.path])}
                }
                done.append(dest)
            }
        } catch {
            for file in done {try? fm.removeItem(at:file)}
            throw error
        }
        return paths
    }
}

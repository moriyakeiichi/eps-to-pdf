import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct Edit {
    var points=[CGPoint]()
    var manual=false
}
struct Sheet: Identifiable {
    let id=UUID()
    let url:URL
    var prepared:Prepared?
    var edit=Edit()
    var history=[Edit]()
    var error:String?
    var output=[URL]()
    var name:String {url.lastPathComponent}
    var numberRange:String {prepared?.numbering.span(edit.points.count) ?? ""}
    var requestedStart = ""
    var numberingIssue: String?
    mutating func apply(_ assignment:Numbering.Assignment, style:Style) {
        numberingIssue=assignment.issue
        guard var p=prepared, p.numbering != assignment.numbers else {return}
        let widthChanged=p.numbering.width != assignment.numbers.width
        p.numbering=assignment.numbers
        prepared=p
        if widthChanged && !edit.manual {edit.points=p.positions(style)}
    }
    mutating func change(_ next:Edit) {
        history.append(edit)
        if history.count>60 {history.removeFirst()}
        edit=next
    }
}

final class Workspace: ObservableObject {
    @Published var sheets=[Sheet]()
    @Published var selection:UUID?
    @Published var number=false
    @Published var copyEPS=false
    @Published var recursive=false
    @Published var destination:URL?
    @Published var style=Style() {
        didSet {
            if style.size != oldValue.size || style.position != oldValue.position ||
                style.rtl != oldValue.rtl || style.spacing != oldValue.spacing {
                for i in sheets.indices where !sheets[i].edit.manual {
                    if let p=sheets[i].prepared { sheets[i].edit.points=p.positions(style) }
                }
                recalculate()
            }
        }
    }
    @Published var job:Job?
    @Published var message="EPSまたはフォルダを追加してください"
    @Published var progress=0.0
    @Published var hover=false
    @Published var zoom:CGFloat=1
    @Published var showResults=false
    @Published var outputs=[URL]()
    private let queue=DispatchQueue(label:"local.eps2pdf.engine",qos:.userInitiated)
    private let root=FileManager.default.temporaryDirectory.appendingPathComponent("EPS2PDF-"+UUID().uuidString,isDirectory:true)
    let engine:Engine
    init(engine:Engine) {self.engine=engine}
    var current:Int? {sheets.firstIndex{$0.id==selection}}
    var selected:Sheet? {current.map{sheets[$0]}}
    var busy:Bool {job != nil}
    var ready:Int {sheets.filter{$0.prepared != nil}.count}
    var marked:Int {number ? sheets.filter{!$0.edit.points.isEmpty}.count : 0}
    var issueText:String? {
        guard number, let i=sheets.firstIndex(where:{$0.numberingIssue != nil}),
              let issue=sheets[i].numberingIssue else {return nil}
        return "\(i+1)件目　\(issue) プレビューは自動番号です。"
    }
    private func recalculate() {
        let plans=Numbering.plan(sheets.map {
            (count:$0.prepared == nil ? 0 : $0.edit.points.count, requested:$0.requestedStart)
        })
        var updated=sheets
        for i in updated.indices where updated[i].prepared != nil {
            updated[i].apply(plans[i],style:style)
        }
        sheets=updated
    }
    func setStart(_ text:String, for id:UUID) {
        guard !busy, let i=sheets.firstIndex(where:{$0.id==id}), sheets[i].requestedStart != text else {return}
        sheets[i].requestedStart=text
        recalculate()
    }
    func cleanup() {
        job?.cancel()
        queue.sync {try? FileManager.default.removeItem(at:root)}
    }
    func choose(_ folder:Bool) {
        guard !busy else {return}
        let p=NSOpenPanel()
        p.canChooseFiles = !folder; p.canChooseDirectories=folder
        p.allowsMultipleSelection=true
        if !folder {p.allowedContentTypes=["eps","epsf"].compactMap{UTType(filenameExtension:$0)}}
        p.prompt="追加"
        if p.runModal() == .OK { add(p.urls) }
    }
    func chooseOutput() {
        let p=NSOpenPanel()
        p.canChooseFiles=false; p.canChooseDirectories=true; p.canCreateDirectories=true
        p.directoryURL=destination
        p.prompt="ここに保存"
        if p.runModal() == .OK {destination=p.url}
    }
    func alert(_ title:String,_ text:String) {
        let a=NSAlert(); a.messageText=title; a.informativeText=text
        a.addButton(withTitle:"閉じる"); a.runModal()
    }
    func add(_ urls:[URL]) {
        guard !busy else { NSSound.beep(); return }
        let token=Job(); job=token
        message="EPSを検索中…"; progress=0
        let recursive=self.recursive
        let seen=Set(sheets.map{$0.url.standardizedFileURL.resolvingSymlinksInPath()})
        queue.async {
            do {
                let files=try Inputs.collect(urls,recursive:recursive).filter{!seen.contains($0.standardizedFileURL.resolvingSymlinksInPath())}
                try token.check()
                let other=files.filter{!Inputs.illustrator($0)}
                DispatchQueue.main.async {
                    self.confirm(files,unknown:other,token:token)
                }
            } catch {
                DispatchQueue.main.async {
                    self.job=nil
                    self.message=token.cancelled ? "追加を中止しました" : "追加できませんでした"
                    if !token.cancelled {self.alert("読み込みエラー",error.localizedDescription)}
                }
            }
        }
    }
    private func confirm(_ files:[URL],unknown:[URL],token:Job) {
        guard !token.cancelled && !files.isEmpty else {
            job=nil; message=token.cancelled ? "追加を中止しました" : "新しく追加できるEPSがありません"; return
        }
        var accepted=files
        if !unknown.isEmpty {
            let a=NSAlert()
            a.alertStyle = .warning
            a.messageText="Illustrator製と判別できないEPSが\(unknown.count)件あります"
            a.informativeText=unknown.prefix(5).map{$0.lastPathComponent}.joined(separator:"\n") +
              (unknown.count>5 ? "\nほか\(unknown.count-5)件" : "") +
              "\n\nプレビュー作成時にPostScriptを実行します。信頼できるファイルだけを読み込んでください。"
            a.addButton(withTitle:"キャンセル")
            a.addButton(withTitle:"すべて読み込む")
            if unknown.count<files.count {a.addButton(withTitle:"判別できた分だけ")}
            let reply=a.runModal()
            if reply == .alertThirdButtonReturn {let skip=Set(unknown);accepted=files.filter{!skip.contains($0)}}
            else if reply != .alertSecondButtonReturn {job=nil; message="追加を中止しました";return}
        }
        let work=accepted.map{Sheet(url:$0)}
        sheets += work; selection=work.first?.id
        message="プレビューを作成中…"
        let style=self.style
        queue.async {
            for (index,file) in work.enumerated() {
                if token.cancelled {break}
                var sheet=file
                do {
                    let p=try self.engine.prepare(file.url,in:self.root,job:token)
                    sheet.prepared=p; sheet.edit.points=p.positions(style)
                } catch is CancellationError {break}
                catch {sheet.error=error.localizedDescription}
                let result=sheet
                DispatchQueue.main.async {
                    if let i=self.sheets.firstIndex(where:{$0.id==result.id}) {
                        self.sheets[i]=result
                        self.recalculate()
                    }
                    self.progress=Double(index+1)/Double(work.count)
                    self.message="読み込み \(index+1) / \(work.count)　\(result.name)"
                }
            }
            DispatchQueue.main.async {
                self.sheets.removeAll{$0.prepared==nil && $0.error==nil}
                if self.current==nil || self.selected?.prepared==nil {
                    self.selection=self.sheets.first(where:{$0.prepared != nil})?.id ?? self.sheets.first?.id
                }
                let failed=self.sheets.count-self.ready
                self.job=nil
                self.message=(token.cancelled ? "中止　" : "")+"変換可能 \(self.ready)件"+(failed>0 ? "　読込エラー \(failed)件" : "")
            }
        }
    }
    func remove(all:Bool=false) {
        guard !busy else {return}
        let old=current ?? 0
        for sheet in sheets where all || sheet.id==selection {
            if let p=sheet.prepared {try? FileManager.default.removeItem(at:p.folder)}
        }
        sheets.removeAll{all || $0.id==selection}
        recalculate()
        selection=sheets.isEmpty ? nil : sheets[min(old,sheets.count-1)].id
        message=sheets.isEmpty ? "EPSまたはフォルダを追加してください" : "変換可能 \(ready)件"
        if sheets.isEmpty {outputs=[]}
    }
    func update(_ points:[CGPoint],id:UUID) {
        guard !busy,number,let i=current,sheets[i].id==id else {return}
        sheets[i].change(Edit(points:points,manual:true))
        recalculate()
    }
    func automatic() {
        guard let i=current,let p=sheets[i].prepared else {return}
        sheets[i].change(Edit(points:p.positions(style)))
        recalculate()
    }
    func undo() {
        guard !busy,number,let i=current, var value=sheets[i].history.popLast() else {return}
        if !value.manual,let p=sheets[i].prepared {value.points=p.positions(style)}
        sheets[i].edit=value
        recalculate()
    }
    func save() {
        guard !busy,ready>0 else {return}
        recalculate()
        guard issueText==nil else {return}
        let work=sheets.filter{$0.prepared != nil}
        let style=self.style, withEPS=copyEPS, numbering=number, directory=destination
        let token=Job();job=token;progress=0;outputs=[]
        message="PDFを保存中…"
        for i in sheets.indices where sheets[i].prepared != nil {sheets[i].error=nil; sheets[i].output=[]}
        queue.async {
            for (index,sheet) in work.enumerated() {
                if token.cancelled {break}
                guard let p=sheet.prepared else {continue}
                let result:Result<[URL],Error>=Result {
                    try self.engine.export(p,points:numbering ? sheet.edit.points : [],style:style,
                                           copyEPS:withEPS,directory:directory,job:token)
                }
                DispatchQueue.main.async {
                    guard let i=self.sheets.firstIndex(where:{$0.id==sheet.id}) else {return}
                    switch result {
                    case .success(let files):
                        self.sheets[i].output=files;self.outputs+=files
                    case .failure(let e):
                        if !(e is CancellationError) {self.sheets[i].error=e.localizedDescription}
                    }
                    self.progress=Double(index+1)/Double(work.count)
                    self.message="保存 \(index+1) / \(work.count)　\(sheet.name)"
                }
            }
            DispatchQueue.main.async {
                self.job=nil
                let failed=self.sheets.filter{$0.error != nil}.count
                let n=self.outputs.filter{$0.pathExtension=="pdf"}.count
                let extra=self.outputs.count-n
                self.message=(token.cancelled ? "中止　" : "")+"PDF \(n)件を保存"+(extra>0 ? "　EPS \(extra)件" : "")+(failed>0 ? "　エラー \(failed)件" : "")
                if failed>0 {self.showResults=true}
            }
        }
    }
}

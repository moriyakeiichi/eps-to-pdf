import SwiftUI
import AppKit

struct MainView:View {
    @ObservedObject var model:Workspace
    let accent=Color(nsColor:NSColor(srgbRed:0.02, green:0.46,blue:0.51,alpha:1))
    var appVersion:String {
        Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.3"
    }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:0) {
                sidebar.frame(width:255)
                Divider()
                editor
            }
            Divider()
            footer
        }
        .frame(minWidth:940,minHeight:620)
        .background(Color(nsColor:.windowBackgroundColor))
        .tint(accent)
        .overlay { if model.hover {RoundedRectangle(cornerRadius:10).strokeBorder(accent,lineWidth:3).padding(5).allowsHitTesting(false)} }
        .onDrop(of:[.fileURL],isTargeted:$model.hover) { providers in
            guard !model.busy else {return false}
            let group=DispatchGroup()
            var files=[Int:URL]()
            for (i,item) in providers.enumerated() {
                group.enter()
                item.loadDataRepresentation(forTypeIdentifier:"public.file-url") { data,_ in
                    DispatchQueue.main.async {
                        if let data=data,let url=URL(dataRepresentation:data,relativeTo:nil),url.isFileURL {files[i]=url}
                        group.leave()
                    }
                }
            }
            group.notify(queue:.main){model.add(files.sorted{$0.key<$1.key}.map{$0.value})}
            return true
        }
        .onChange(of:model.selection){_ in model.zoom=1}
        .sheet(isPresented:$model.showResults){Results(model:model)}
    }
    var sidebar:some View {
        VStack(spacing:0) {
            VStack(alignment:.leading,spacing:13) {
                HStack(spacing:9) {
                    Image(systemName:"square.stack.3d.up.fill").font(.system(size:22)).foregroundColor(accent)
                    Text("EPSファイル").font(.system(size:17,weight:.semibold))
                    Spacer()
                    Text("\(model.sheets.count) 件").foregroundStyle(.secondary).monospacedDigit()
                }
                HStack {
                    Button {model.choose(false)} label: {Label("EPSを追加",systemImage:"plus").frame(maxWidth:.infinity)}
                        .keyboardShortcut("o")
                    Button {model.choose(true)} label: {Label("フォルダ",systemImage:"folder").frame(maxWidth:.infinity)}
                        .keyboardShortcut("o",modifiers:[.command,.shift])
                }
                Toggle("下位フォルダも検索",isOn:$model.recursive).font(.callout).help("次に追加するフォルダから適用します")
            }.padding(15).disabled(model.busy)
            Divider()
            if model.sheets.isEmpty {
                Spacer()
                VStack(spacing:8) {
                    Image(systemName:"tray").font(.system(size:27))
                    Text("ファイルはありません").font(.callout)
                }.foregroundStyle(.secondary)
                Spacer()
            } else {
                List(selection:$model.selection) {
                    ForEach(model.sheets) { sheet in
                        HStack(spacing:9) {
                            Image(systemName:(sheet.error != nil || (model.number && sheet.numberingIssue != nil)) ? "exclamationmark.triangle.fill" : (sheet.prepared == nil ? "clock" : "doc.richtext"))
                                .font(.title2)
                            VStack(alignment:.leading,spacing:4) {
                                Text(sheet.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                if sheet.error != nil { Text("エラー").font(.caption) }
                                else if sheet.prepared == nil {Text("読み込み待ち").font(.caption)}
                                else if !model.number {Text("通常変換").font(.caption).opacity(0.72)}
                                else {
                                    if sheet.numberingIssue != nil {
                                        Text("開始番号を確認").font(.caption).foregroundStyle(.orange)
                                    } else {
                                        HStack(spacing:5) {
                                            Text(sheet.numberRange + (sheet.requestedStart.isEmpty ? "" : " ・ 開始指定"))
                                                .font(.caption).opacity(0.85)
                                            if sheet.edit.manual {
                                                Text("手動")
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal,5).padding(.vertical,1)
                                                    .background(Color.orange.opacity(0.18),in:Capsule())
                                                    .foregroundStyle(.orange)
                                            }
                                        }
                                    }
                                }
                            }
                            Spacer()
                            if !sheet.output.isEmpty {
                                Button {NSWorkspace.shared.activateFileViewerSelecting(sheet.output)} label:{Image(systemName:"folder.badge.checkmark")}
                                    .buttonStyle(.plain).help("前回の出力をFinderで表示")
                            }
                        }.padding(.vertical,5).contentShape(Rectangle()).tag(sheet.id).help(sheet.url.path)
                    }
                }.listStyle(.sidebar).scrollContentBackground(.hidden)
            }
            Divider()
            HStack {
                Button("選択項目を外す"){model.remove()}.disabled(model.current==nil).help("選択したEPSをリストから外します")
                Spacer()
                Button("すべて外す"){model.remove(all:true)}.disabled(model.sheets.isEmpty)
            }.controlSize(.small).padding(13).disabled(model.busy)
        }.background(.regularMaterial)
    }
    var editor:some View {
        VStack(spacing:0) {
            VStack(alignment:.leading,spacing:12) {
                HStack(spacing:14) {
                    Toggle("図ごとに番号を付ける",isOn:$model.number).toggleStyle(.switch).font(.headline)
                    Spacer()
                    Toggle("番号入りEPSも別名で保存",isOn:$model.copyEPS)
                        .disabled(!model.number).help("番号がある場合だけ、元のEPSに手を加えず、番号を描いた別のEPSを作ります")
                }
                if model.number {options}
            }.padding(.horizontal,19).padding(.vertical,14).disabled(model.busy)
            Divider()
            if let sheet=model.selected {
                if let p=sheet.prepared {
                    preview(sheet,p)
                } else if let e=sheet.error {
                    VStack(spacing:12){
                        Label("このEPSを読み込めませんでした",systemImage:"exclamationmark.triangle").font(.headline)
                        Text(e).lineLimit(10).textSelection(.enabled).foregroundStyle(.secondary)
                    }.padding(25).frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {ProgressView("読み込み中…").frame(maxWidth:.infinity,maxHeight:.infinity)}
            } else {empty}
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    var options:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:16) {
                Picker("番号",selection:$model.style.plate) {
                    ForEach(Plate.allCases,id:\.self){Text($0.rawValue)}
                }.fixedSize()
                Stepper(value:$model.style.size,in:6...60,step:1) {
                    Text("\(Int(model.style.size)) pt").monospacedDigit().frame(width:45,alignment:.trailing)
                }.fixedSize()
                Spacer()
                if let sheet=model.selected, let p=sheet.prepared {
                    HStack(spacing:7) {
                        Text("このEPSの開始番号")
                        TextField("自動（"+p.numbering.label(0)+"）",text:Binding(
                            get:{ model.sheets.first(where:{$0.id==sheet.id})?.requestedStart ?? "" },
                            set:{ model.setStart($0,for:sheet.id) }
                        ))
                        .accessibilityLabel("このEPSの開始番号")
                        .id(sheet.id).textFieldStyle(.roundedBorder).frame(width:106)
                        .help("指定する数字を入力します。空欄にすると、前の最大番号を十の位まで切り上げて1を足します。")
                        Button("自動に戻す"){model.setStart("",for:sheet.id)}
                            .disabled(sheet.requestedStart.isEmpty)
                    }
                } else {
                    Text("EPSを選択すると開始番号を指定できます").foregroundStyle(.secondary).font(.callout)
                }
            }
            let isManual = model.selected?.edit.manual == true
            HStack(spacing:11) {
                Text("自動配置").fontWeight(.medium)
                Picker("図の間隔",selection:$model.style.spacing) {
                    ForEach(Spacing.allCases,id:\.self){Text($0.rawValue)}
                }.fixedSize().help("図がつながる場合は「狭い」、1点が分かれる場合は「広い」を選びます")
                Picker("位置",selection:$model.style.position) {
                    ForEach(Position.allCases,id:\.self){Text($0.rawValue)}
                }.fixedSize()
                Picker("順序",selection:$model.style.rtl) {
                    Text("左 → 右").tag(false)
                    Text("右 → 左").tag(true)
                }.fixedSize()
                Spacer()
            }
            .opacity(isManual ? 0.55 : 1)
            if isManual {
                HStack(spacing:10) {
                    Label("このEPSは手動配置です（上の自動配置設定は反映されません）",systemImage:"hand.draw.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal:false,vertical:true)
                    Spacer()
                    Button("自動配置に戻す"){model.automatic()}
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .controlSize(.small)
                }
                .padding(.horizontal,11).padding(.vertical,7)
                .background(Color.orange.opacity(0.11),in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(Color.orange.opacity(0.35),lineWidth:1))
                .help("他の「自動配置」のEPSには上の設定が反映されます。")
            }
        }.controlSize(.regular)
    }
    var empty:some View {
        VStack(spacing:16) {
            Spacer()
            Image(systemName:"doc.badge.arrow.up").font(.system(size:57,weight:.light)).foregroundStyle(accent)
            Text("EPSをここにドロップ").font(.system(size:22,weight:.semibold))
            Text("複数のファイルやフォルダをまとめて追加できます。").foregroundStyle(.secondary)
            Button("ファイルを選ぶ…"){model.choose(false)}.controlSize(.large).disabled(model.busy)
            Spacer()
            Text("元のEPSは変更しません。変換はこのMac内で行います。").font(.callout).foregroundStyle(.secondary).padding(.bottom,18)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(accent.opacity(0.035))
        .overlay {RoundedRectangle(cornerRadius:14).stroke(accent.opacity(0.45),style:StrokeStyle(lineWidth:1.5,dash:[6,5]))}
        .padding(22)
    }
    func preview(_ sheet:Sheet,_ p:Prepared) -> some View {
        VStack(spacing:0) {
            HStack {
                Text(sheet.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle).help(sheet.url.path)
                if model.number {
                    Text(sheet.edit.points.isEmpty ? "番号なし" : "\(sheet.numberRange)（\(sheet.edit.points.count)点）")
                        .foregroundStyle(accent).fontWeight(.semibold)
                    Label(sheet.edit.manual ? "手動配置" : "自動配置",
                          systemImage:sheet.edit.manual ? "hand.draw" : "sparkles")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal,8).padding(.vertical,2)
                        .background((sheet.edit.manual ? Color.orange : accent).opacity(0.14),in:Capsule())
                        .foregroundStyle(sheet.edit.manual ? .orange : accent)
                }
                Spacer()
                Button {model.zoom=max(1,model.zoom/1.5)} label:{Image(systemName:"minus.magnifyingglass")}.disabled(model.zoom<=1)
                Button("全体"){model.zoom=1}
                Button {model.zoom=min(8,model.zoom*1.5)} label:{Image(systemName:"plus.magnifyingglass")}.disabled(model.zoom>=8)
            }.controlSize(.small).padding(.horizontal,18).padding(.vertical,10)
            if let warning=p.warning {
                Text(warning).font(.caption).lineLimit(2).foregroundStyle(.orange).help(warning).padding(.bottom,5)
            }
            GeometryReader { geo in
                let size=p.map.page
                let scale=max(0.001,min((geo.size.width-44)/size.width,(geo.size.height-44)/size.height))*model.zoom
                ScrollView([.horizontal,.vertical]) {
                    Paper(prepared:p,points:model.number ? sheet.edit.points : [],style:model.style,editable:model.number && !model.busy) {
                        model.update($0,id:sheet.id)
                    }
                    .frame(width:size.width*scale,height:size.height*scale)
                    .shadow(color:.black.opacity(0.18),radius:4,y:2).padding(20)
                    .frame(minWidth:geo.size.width,minHeight:geo.size.height)
                }.id(sheet.id).background(Color(nsColor:.underPageBackgroundColor))
            }
            if model.number {
                VStack(spacing:9) {
                    HStack(spacing:10) {
                        Button("自動配置に戻す"){model.automatic()}.disabled(!sheet.edit.manual)
                        Button("番号を消去"){model.update([],id:sheet.id)}.disabled(sheet.edit.points.isEmpty)
                        Button {model.undo()} label:{Label("元に戻す",systemImage:"arrow.uturn.backward")}
                            .disabled(sheet.history.isEmpty).keyboardShortcut("z")
                        Spacer()
                        Text(sheet.edit.manual ? "手動配置中（自動配置に戻すと手動編集はリセットされます）" : "プレビューを操作すると手動配置になります")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text("クリックで追加　 ドラッグで移動　 右クリックで削除・順番変更")
                        .font(.callout).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading)
                }.padding(.horizontal,18).padding(.vertical,12).disabled(model.busy)
            }
        }
    }
    var footer:some View {
        VStack(spacing:10) {
            HStack(spacing:10) {
                Text("保存先").fontWeight(.medium)
                Image(systemName:"folder").foregroundStyle(accent)
                Text(model.destination?.path ?? "元のEPSと同じフォルダ").lineLimit(1).truncationMode(.middle)
                    .help(model.destination?.path ?? "入力ファイルごとに同じ場所に保存します")
                Button("変更…"){model.chooseOutput()}.disabled(model.busy)
                if model.destination != nil {Button("元に戻す"){model.destination=nil}.disabled(model.busy)}
                Spacer()
                if model.number && model.ready>0 {
                    Text("番号あり \(model.marked)件　なし \(model.ready-model.marked)件").foregroundStyle(.secondary)
                }
            }.controlSize(.small)
            HStack(spacing:12) {
                if model.busy {ProgressView(value:model.progress).frame(width:100)}
                if let issue=model.issueText {
                    Label(issue, systemImage:"exclamationmark.triangle.fill")
                        .foregroundStyle(.red).font(.callout).fixedSize(horizontal:false,vertical:true)
                } else {
                    Text(model.message).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                if !model.outputs.isEmpty {
                    Button("Finderで表示"){NSWorkspace.shared.activateFileViewerSelecting(model.outputs)}.disabled(model.busy)
                }
                if model.sheets.contains(where:{$0.error != nil || !$0.output.isEmpty}) {
                    Button("結果"){model.showResults=true}.disabled(model.busy)
                }
                if model.busy {
                    Button("中止"){model.job?.cancel()}.controlSize(.large)
                } else {
                    Button(model.ready>0 ? "PDFに変換（\(model.ready)件）" : "PDFに変換"){model.save()}
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(model.ready==0 || model.issueText != nil)
                }
            }
            HStack {
                Spacer()
                Text("v\(appVersion)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.top,-2)
        }.padding(.horizontal,19).padding(.top,14).padding(.bottom,8)
    }
}

struct Results:View {
    @ObservedObject var model:Workspace
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("変換結果").font(.title2.bold())
            List {
                ForEach(model.sheets) { sheet in
                    VStack(alignment:.leading,spacing:6) {
                        Text(sheet.name).bold().help(sheet.url.path)
                        if let e=sheet.error { Text(e).foregroundColor(.red).textSelection(.enabled) }
                        if sheet.output.isEmpty && sheet.error==nil {Text("未保存").foregroundStyle(.secondary)}
                        ForEach(sheet.output,id:\.self){file in
                            HStack {
                                Text(file.path).font(.callout).textSelection(.enabled)
                                Spacer()
                                Button("表示"){NSWorkspace.shared.activateFileViewerSelecting([file])}
                            }
                        }
                    }.padding(.vertical,6)
                }
            }
            HStack{Spacer();Button("閉じる"){model.showResults=false}.keyboardShortcut(.defaultAction)}
        }.padding(20).frame(width:650,height:445)
    }
}

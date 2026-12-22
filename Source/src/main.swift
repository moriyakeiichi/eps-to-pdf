import AppKit
import SwiftUI

final class Delegate:NSObject,NSApplicationDelegate,NSWindowDelegate {
    var window:NSWindow!
    var model:Workspace!
    var pending=[URL]()
    func applicationDidFinishLaunching(_ notification:Notification) {
        #if UITEST
        let exe=URL(fileURLWithPath:CommandLine.arguments[1])
        #else
        let exe=Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/gs")
        #endif
        model=Workspace(engine:Engine(gs:exe))
        menu()
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:1080,height:730),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window.title="EPS → PDF"
        window.isReleasedWhenClosed=false
        window.delegate=self
        let hosting=NSHostingView(rootView:MainView(model:model))
        hosting.sizingOptions = [.minSize]
        window.contentView=hosting
        window.contentMinSize=NSSize(width:940,height:620)
        window.center()
        #if UITEST
        window.displayIfNeeded()
        testUI(model,window:window)
        #else
        window.setFrameAutosaveName("EPSNumberingWindow")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        if !pending.isEmpty {model.add(pending); pending=[]}
        #endif
    }
    func application(_ application:NSApplication,open urls:[URL]) {
        if model==nil {pending+=urls;return}
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        if model.busy {
            pending+=urls
            if pending.count==urls.count {drain()}
        } else {model.add(urls)}
    }
    func drain() {
        if model.busy {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.35){self.drain()}
        } else if !pending.isEmpty {let files=pending;pending=[];model.add(files)}
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
    func windowShouldClose(_ sender:NSWindow)->Bool {
        if model.busy {NSApp.terminate(nil);return false}
        return true
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        if model?.busy==true {
            let alert=NSAlert()
            alert.messageText="処理を中止して終了しますか？"
            alert.informativeText="保存済みのファイルは残ります。"
            alert.addButton(withTitle:"処理を続ける");alert.addButton(withTitle:"中止して終了")
            if alert.runModal() == .alertFirstButtonReturn {return .terminateCancel}
        }
        return .terminateNow
    }
    func applicationWillTerminate(_ notification:Notification) {model?.cleanup()}
    @objc func help() {
        if let url=Bundle.main.url(forResource:"使い方",withExtension:"txt"){NSWorkspace.shared.open(url)}
    }
    @objc func about() {NSApp.orderFrontStandardAboutPanel(nil)}
    func menu() {
        let menu=NSMenu()
        func section(_ title:String)->NSMenu {
            let item=NSMenuItem();menu.addItem(item);let section=NSMenu(title:title);item.submenu=section;return section
        }
        let app=section("EPS → PDF")
        app.addItem(withTitle:"EPS → PDF について",action:#selector(about),keyEquivalent:"")
        app.addItem(.separator())
        app.addItem(withTitle:"EPS → PDF を隠す",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:"EPS → PDF を終了",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let file=section("ファイル")
        file.addItem(withTitle:"EPSを追加…",action:#selector(openFile),keyEquivalent:"o")
        let folder=file.addItem(withTitle:"フォルダを追加…",action:#selector(openFolder),keyEquivalent:"o")
        folder.keyEquivalentModifierMask=[.command,.shift]
        file.addItem(.separator())
        file.addItem(withTitle:"ウインドウを閉じる",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit=section("編集")
        edit.addItem(withTitle:"番号の編集を元に戻す",action:#selector(undoEdit),keyEquivalent:"z")
        edit.addItem(withTitle:"カット",action:#selector(NSText.cut(_:)),keyEquivalent:"x")
        edit.addItem(withTitle:"ペースト",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        edit.addItem(withTitle:"コピー",action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        edit.addItem(withTitle:"すべてを選択",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        let helpMenu=section("ヘルプ")
        helpMenu.addItem(withTitle:"使い方",action:#selector(help),keyEquivalent:"?")
        NSApp.mainMenu=menu
    }
    @objc func openFile(){model.choose(false)}
    @objc func openFolder(){model.choose(true)}
    @objc func undoEdit(){model.undo()}
}
let application=NSApplication.shared
let delegate=Delegate()
#if UITEST
NSLog("offscreen test")
delegate.applicationDidFinishLaunching(Notification(name:NSApplication.didFinishLaunchingNotification))
NSLog("views ready")
RunLoop.main.run(until:Date(timeIntervalSinceNow:35))
exit(3)
#else
application.setActivationPolicy(.regular)
application.delegate=delegate
application.run()
#endif

// iOS 外殼：全螢幕 WKWebView 載入與 Android 版相同的遊戲（Web/index.html）
import UIKit
import WebKit
import AVFoundation

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions opts: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // 靜音鍵打開時也有引擎聲，並可與音樂同時播放
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        application.isIdleTimerDisabled = true
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = GameViewController()
        window?.makeKeyAndVisible()
        return true
    }
    // 切到背景自動暫停
    func applicationWillResignActive(_ application: UIApplication) {
        (window?.rootViewController as? GameViewController)?.web.evaluateJavaScript("window.__pause&&__pause()", completionHandler: nil)
    }
}

final class GameViewController: UIViewController, WKNavigationDelegate {
    private(set) var web: WKWebView!

    override func loadView() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        web = WKWebView(frame: .zero, configuration: cfg)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsLinkPreview = false
        web.navigationDelegate = self
        view = web
    }
    override func viewDidLoad() {
        super.viewDidLoad()
        guard let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Web") else { return }
        web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    // 搖桿靠近螢幕邊緣，避免誤觸系統手勢
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }

    // 系統記憶體不足把網頁收掉時，自動重新載入
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    #if DEBUG
    // 自動測試：模擬器編譯時由環境變數 RCSIM_TEST 帶入 JS，定時把結果寫到 Documents/test.txt
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let js = ProcessInfo.processInfo.environment["RCSIM_TEST"] else { return }
        let out = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("test.txt")
        webView.evaluateJavaScript(js) { _, _ in }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            webView.evaluateJavaScript("String(window.__test)") { r, e in try? "\(r ?? "nil") \(e.map { "\($0)" } ?? "")".write(to: out, atomically: true, encoding: .utf8) }
        }
    }
    #endif
}

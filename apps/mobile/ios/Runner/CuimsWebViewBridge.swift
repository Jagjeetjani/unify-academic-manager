import Flutter
import Foundation
import UIKit
import WebKit

/// Hardened, off-screen iOS `WKWebView` bridge for CUIMS (`students.cuchd.in`).
///
/// Matches `CuimsWebViewBridge.kt` 1-for-1 on MethodChannel
/// `com.cupulse.academics/cuims_webview`.
///
/// Security invariants:
/// - Strict HTTPS host pinning (`students.cuchd.in` only) on navigation & requests.
/// - Zero SSL error bypasses.
/// - Zero logging of passwords, cookies, UIDs, or student names.
/// - All commands are strictly serialized (FIFO) on the main thread.
final class CuimsWebViewBridge: NSObject, WKNavigationDelegate {
    static let channelName = "com.cupulse.academics/cuims_webview"
    private static let allowedHost = "students.cuchd.in"
    private static let baseURLString = "https://students.cuchd.in"

    private final class SafeResult {
        private let delegate: FlutterResult
        private var answered = false

        init(_ delegate: @escaping FlutterResult) {
            self.delegate = delegate
        }

        func success(_ value: Any?) {
            guard !answered else { return }
            answered = true
            delegate(value)
        }

        func notImplemented() {
            guard !answered else { return }
            answered = true
            delegate(FlutterMethodNotImplemented)
        }
    }

    private var webView: WKWebView?
    private var queue: [(timeout: TimeInterval, task: (@escaping () -> Void) -> Void)] = []
    private var busy = false
    private var pageGen: Int = 0
    private var onNextPageFinished: ((String) -> Void)?
    private var asyncCounter: Int = 1
    private var lastLoadedUrl: String = "\(baseURLString)/StudentHome.aspx"

    func register(with messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
        channel.setMethodCallHandler { [weak self] call, rawResult in
            self?.handle(call, result: SafeResult(rawResult))
        }
    }

    private func isAllowedURL(_ url: URL?) -> Bool {
        guard let url = url,
              let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased() else {
            return false
        }
        return scheme == "https" && host == Self.allowedHost
    }

    private func resolvePinnedURL(_ pathOrUrl: String) -> String? {
        let trimmed = pathOrUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let full: String
        if trimmed.hasPrefix("/") && !trimmed.hasPrefix("//") {
            full = Self.baseURLString + trimmed
        } else if trimmed.hasPrefix("https://\(Self.allowedHost)/") || trimmed == Self.baseURLString {
            full = trimmed
        } else {
            return nil
        }
        return isAllowedURL(URL(string: full)) ? full : nil
    }

    private func ensureWebView() -> WKWebView {
        if let existing = webView { return existing }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        if #available(iOS 14.0, *) {
            config.defaultWebpagePreferences.allowsContentJavaScript = true
        } else {
            config.preferences.javaScriptEnabled = true
        }

        let wv = WKWebView(frame: CGRect(x: -5000, y: -5000, width: 480, height: 800), configuration: config)
        wv.navigationDelegate = self
        wv.isUserInteractionEnabled = false
        wv.alpha = 0.01

        // Attach off-screen inside the active window so WebKit runs canvas/timers at full speed.
        if let window = Self.activeWindow() {
            window.insertSubview(wv, at: 0)
        }
        webView = wv
        return wv
    }

    private static func activeWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let key = scene.windows.first(where: { $0.isKeyWindow }) {
                return key
            }
            if let first = scene.windows.first {
                return first
            }
        }
        return nil
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        let url = navigationAction.request.url
        let scheme = url?.scheme?.lowercased() ?? ""
        if scheme == "about" || scheme == "data" || scheme == "blob" || isAllowedURL(url) {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageGen += 1
        let urlStr = webView.url?.absoluteString ?? ""
        if urlStr.hasPrefix("https://\(Self.allowedHost)/") && !urlStr.lowercased().contains("error.html") {
            lastLoadedUrl = urlStr
        }
        if let cb = onNextPageFinished, !urlStr.isEmpty, urlStr != "about:blank" {
            onNextPageFinished = nil
            cb(urlStr)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let urlStr = webView.url?.absoluteString ?? ""
        if let cb = onNextPageFinished {
            onNextPageFinished = nil
            cb(urlStr)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let urlStr = webView.url?.absoluteString ?? ""
        if let cb = onNextPageFinished {
            onNextPageFinished = nil
            cb(urlStr)
        }
    }

    // MARK: - MethodChannel Dispatch & Serial FIFO Queue

    private func handle(_ call: FlutterMethodCall, result: SafeResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        let timeout: TimeInterval
        switch call.method {
        case "startLoginStep1", "submitLoginStep2":
            timeout = 65
        case "getCookies", "hydrateCookies", "clearSession":
            timeout = 10
        default:
            timeout = 40
        }

        enqueue(timeout: timeout, result: result) { [weak self] done in
            guard let self = self else {
                done()
                return
            }
            switch call.method {
            case "startLoginStep1":
                self.handleStartLoginStep1(uid: args["uid"] as? String ?? "", result: result, done: done)
            case "reloadCaptcha":
                self.handleReloadCaptcha(result: result, done: done)
            case "submitLoginStep2":
                self.handleSubmitLoginStep2(
                    password: args["password"] as? String ?? "",
                    captchaText: args["captchaText"] as? String ?? "",
                    result: result,
                    done: done
                )
            case "fetchPage":
                self.handleFetchPage(
                    path: args["path"] as? String ?? "",
                    waitForSelector: args["waitForSelector"] as? String,
                    extraWaitMs: args["extraWaitMs"] as? Int ?? 0,
                    result: result,
                    done: done
                )
            case "postWebMethod":
                self.handlePostWebMethod(
                    path: args["path"] as? String ?? "",
                    jsonBody: args["jsonBody"] as? String ?? "{}",
                    result: result,
                    done: done
                )
            case "postForm":
                self.handlePostForm(
                    path: args["path"] as? String ?? "",
                    formBody: args["formBody"] as? String ?? "",
                    result: result,
                    done: done
                )
            case "selectDropdownAndWait":
                self.handleSelectDropdownAndWait(
                    selectCss: args["selectCss"] as? String ?? "",
                    optionValue: args["optionValue"] as? String ?? "",
                    waitMs: args["waitMs"] as? Int ?? 2500,
                    result: result,
                    done: done
                )
            case "fetchBinary":
                self.handleFetchBinary(path: args["path"] as? String ?? "", result: result, done: done)
            case "downloadLecturePlanPdf":
                self.handleDownloadLecturePlanPdf(
                    courseCode: args["courseCode"] as? String ?? "",
                    eventTarget: args["eventTarget"] as? String ?? "",
                    eventArg: args["eventArg"] as? String ?? "",
                    result: result,
                    done: done
                )
            case "hydrateCookies":
                self.handleHydrateCookies(cookieHeader: args["cookieHeader"] as? String ?? "", result: result, done: done)
            case "getCookies":
                self.readCookieHeader { header in
                    result.success(header)
                    done()
                }
            case "clearSession":
                self.handleClearSession(result: result, done: done)
            default:
                result.notImplemented()
                done()
            }
        }
    }

    private func enqueue(timeout: TimeInterval, result: SafeResult, task: @escaping (@escaping () -> Void) -> Void) {
        DispatchQueue.main.async {
            self.queue.append((timeout: timeout, task: { done in
                let watchdog = DispatchWorkItem { [weak self] in
                    self?.onNextPageFinished = nil
                    self?.webView?.stopLoading()
                    result.success([
                        "ok": false,
                        "errorCode": "timeout",
                        "message": "WebView command timed out."
                    ])
                    done()
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: watchdog)
                task {
                    watchdog.cancel()
                    done()
                }
            }))
            self.drain()
        }
    }

    private func drain() {
        guard !busy, !queue.isEmpty else { return }
        let next = queue.removeFirst()
        busy = true
        var released = false
        next.task { [weak self] in
            guard !released else { return }
            released = true
            DispatchQueue.main.async {
                self?.busy = false
                self?.drain()
            }
        }
    }

    // MARK: - JS / Navigation Helpers

    private static func jsQuote(_ raw: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [raw]),
              let str = String(data: data, encoding: .utf8),
              str.count >= 2 else {
            return "\"\""
        }
        return String(str.dropFirst().dropLast())
    }

    private func evalJS(_ wv: WKWebView, _ js: String, timeout: TimeInterval = 4.0, completion: @escaping (Any?) -> Void) {
        var fired = false
        let fallback = DispatchWorkItem {
            guard !fired else { return }
            fired = true
            completion(nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: fallback)
        wv.evaluateJavaScript(js) { value, _ in
            fallback.cancel()
            guard !fired else { return }
            fired = true
            completion(value)
        }
    }

    private func pollCondition(
        _ wv: WKWebView,
        jsExpr: String,
        timeout: TimeInterval,
        interval: TimeInterval = 0.15,
        onResult: @escaping (Any?) -> Void
    ) {
        let deadline = Date().addingTimeInterval(timeout)
        func step() {
            evalJS(wv, jsExpr) { value in
                var ready = false
                if let b = value as? Bool {
                    ready = b
                } else if let s = value as? String {
                    ready = !s.isEmpty
                } else if let n = value as? NSNumber {
                    ready = n.boolValue
                } else if value != nil && !(value is NSNull) {
                    ready = true
                }
                if ready || Date() >= deadline {
                    onResult(value)
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + interval) {
                        step()
                    }
                }
            }
        }
        step()
    }

    private func loadAndWait(
        _ wv: WKWebView,
        urlString: String,
        timeout: TimeInterval,
        referer: String? = nil,
        onLoaded: @escaping (Bool, String) -> Void
    ) {
        guard let url = URL(string: urlString), isAllowedURL(url) else {
            onLoaded(false, urlString)
            return
        }
        var replied = false
        let timer = DispatchWorkItem { [weak self] in
            guard !replied else { return }
            replied = true
            self?.onNextPageFinished = nil
            onLoaded(false, wv.url?.absoluteString ?? urlString)
        }
        onNextPageFinished = { finishedUrl in
            guard !replied else { return }
            replied = true
            timer.cancel()
            onLoaded(true, finishedUrl)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: timer)
        var req = URLRequest(url: url)
        if let ref = referer, !ref.isEmpty {
            req.setValue(ref, forHTTPHeaderField: "Referer")
        }
        wv.load(req)
    }

    private func readDomState(_ wv: WKWebView, completion: @escaping (String, String) -> Void) {
        let js = """
        (function() {
            return JSON.stringify({
                url: window.location.href || '',
                html: document.documentElement ? document.documentElement.outerHTML : ''
            });
        })()
        """
        evalJS(wv, js, timeout: 6.0) { value in
            if let str = value as? String,
               let data = str.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                completion(obj["url"] as? String ?? (wv.url?.absoluteString ?? ""), obj["html"] as? String ?? "")
            } else {
                completion(wv.url?.absoluteString ?? "", "")
            }
        }
    }

    private func extractCaptchaPngBase64(_ wv: WKWebView, timeout: TimeInterval = 10.0, completion: @escaping (String) -> Void) {
        let readyJs = """
        (function() {
            var img = document.querySelector('#imgCaptcha');
            return !!(img && img.complete && img.naturalWidth > 0 && img.naturalHeight > 0);
        })()
        """
        pollCondition(wv, jsExpr: readyJs, timeout: timeout, interval: 0.12) { ok in
            let isReady = (ok as? Bool) ?? ((ok as? NSNumber)?.boolValue ?? false)
            guard isReady else {
                completion("")
                return
            }
            let capJs = """
            (function() {
                try {
                    var img = document.querySelector('#imgCaptcha');
                    if (!img || !img.naturalWidth) return '';
                    var c = document.createElement('canvas');
                    c.width = img.naturalWidth;
                    c.height = img.naturalHeight;
                    var ctx = c.getContext('2d');
                    ctx.drawImage(img, 0, 0);
                    var url = c.toDataURL('image/png');
                    var idx = url.indexOf(',');
                    return idx >= 0 ? url.substring(idx + 1) : '';
                } catch (e) {
                    return '';
                }
            })()
            """
            self.evalJS(wv, capJs) { v in
                completion(v as? String ?? "")
            }
        }
    }

    private func readCookieHeader(completion: @escaping (String) -> Void) {
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            let scoped = cookies.filter { cookie in
                let d = cookie.domain.lowercased()
                return d == Self.allowedHost || d == ".\(Self.allowedHost)" || d.hasSuffix(".\(Self.allowedHost)")
            }
            let header = scoped.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            completion(header)
        }
    }

    private func clearCuimsCookies(completion: @escaping () -> Void) {
        let store = WKWebsiteDataStore.default()
        store.httpCookieStore.getAllCookies { cookies in
            let group = DispatchGroup()
            for cookie in cookies {
                let d = cookie.domain.lowercased()
                if d == Self.allowedHost || d == ".\(Self.allowedHost)" || d.hasSuffix("cuchd.in") {
                    group.enter()
                    store.httpCookieStore.delete(cookie) {
                        group.leave()
                    }
                }
            }
            group.notify(queue: .main) {
                completion()
            }
        }
    }

    // MARK: - Method Implementations

    private func handleStartLoginStep1(uid: String, result: SafeResult, done: @escaping () -> Void) {
        var replied = false
        func finish(_ payload: [String: Any]) {
            guard !replied else { return }
            replied = true
            result.success(payload)
            done()
        }

        let wv = ensureWebView()
        wv.stopLoading()
        onNextPageFinished = nil

        clearCuimsCookies {
            self.loadAndWait(wv, urlString: "\(Self.baseURLString)/Login.aspx", timeout: 25) { _, _ in
                self.pollCondition(wv, jsExpr: "!!document.querySelector('#txtUserId, input[name=\"txtUserId\"]')", timeout: 12) { found in
                    let okFound = (found as? Bool) ?? ((found as? NSNumber)?.boolValue ?? false)
                    guard okFound else {
                        self.readDomState(wv) { url, html in
                            finish([
                                "ok": false,
                                "errorCode": "parseError",
                                "message": "CUIMS login page did not load UID field.",
                                "finalUrl": url,
                                "html": html
                            ])
                        }
                        return
                    }

                    let quotedUid = Self.jsQuote(uid.trimmingCharacters(in: .whitespacesAndNewlines))
                    let startGen = self.pageGen
                    let submitJs = """
                    (function() {
                        var inp = document.querySelector('#txtUserId, input[name="txtUserId"]');
                        if (!inp) return 'missing';
                        inp.focus();
                        inp.value = \(quotedUid);
                        inp.dispatchEvent(new Event('input', { bubbles: true }));
                        inp.dispatchEvent(new Event('change', { bubbles: true }));
                        var btn = document.querySelector('#btnNext, input[name="btnNext"]');
                        if (btn) {
                            setTimeout(function() { btn.click(); }, 0);
                            return 'clicked';
                        }
                        if (inp.form) {
                            setTimeout(function() { inp.form.submit(); }, 0);
                            return 'submitted';
                        }
                        return 'nobtn';
                    })()
                    """
                    self.evalJS(wv, submitJs) { action in
                        let act = action as? String ?? ""
                        guard act == "clicked" || act == "submitted" else {
                            finish([
                                "ok": false,
                                "errorCode": "parseError",
                                "message": "Could not submit CUIMS UID step."
                            ])
                            return
                        }

                        let deadline = Date().addingTimeInterval(20)
                        func waitStep2() {
                            let jsCheck = """
                            (function() {
                                var url = window.location.href || '';
                                var hasPwd = !!document.querySelector('#txtLoginPassword, input[name="txtLoginPassword"]');
                                var hasImg = !!document.querySelector('#imgCaptcha');
                                var body = (document.body && document.body.innerText || '').toLowerCase();
                                var bad = body.indexOf('invalid user') >= 0 ||
                                          body.indexOf('invalid uid') >= 0 ||
                                          body.indexOf('user not found') >= 0 ||
                                          body.indexOf('does not exist') >= 0 ||
                                          body.indexOf('not registered') >= 0 ||
                                          body.indexOf('incorrect user') >= 0 ||
                                          body.indexOf('invalid login') >= 0;
                                if (hasPwd || hasImg) return 'step2';
                                if (bad) return 'baduid';
                                if (url.toLowerCase().indexOf('identifier1=') >= 0 && \(self.pageGen) > \(startGen)) return 'step2';
                                return '';
                            })()
                            """
                            self.evalJS(wv, jsCheck) { statusObj in
                                let status = statusObj as? String ?? ""
                                switch status {
                                case "step2":
                                    self.extractCaptchaPngBase64(wv, timeout: 10) { b64 in
                                        self.readDomState(wv) { url, html in
                                            finish([
                                                "ok": true,
                                                "captchaBase64": b64,
                                                "step2Url": url,
                                                "html": html
                                            ])
                                        }
                                    }
                                case "baduid":
                                    self.readDomState(wv) { url, html in
                                        finish([
                                            "ok": false,
                                            "errorCode": "invalidCredentials",
                                            "message": "CUIMS UID not recognized. Check your UID and try again.",
                                            "finalUrl": url,
                                            "html": html
                                        ])
                                    }
                                default:
                                    if Date() >= deadline {
                                        self.readDomState(wv) { url, html in
                                            finish([
                                                "ok": false,
                                                "errorCode": "timeout",
                                                "message": "Timed out waiting for CUIMS password screen.",
                                                "finalUrl": url,
                                                "html": html
                                            ])
                                        }
                                    } else {
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { waitStep2() }
                                    }
                                }
                            }
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { waitStep2() }
                    }
                }
            }
        }
    }

    private func handleReloadCaptcha(result: SafeResult, done: @escaping () -> Void) {
        var replied = false
        func finish(_ payload: [String: Any]) {
            guard !replied else { return }
            replied = true
            result.success(payload)
            done()
        }

        let wv = ensureWebView()
        evalJS(wv, "(function(){var i=document.querySelector('#imgCaptcha');return i?i.getAttribute('src')||'':'';})()") { prevObj in
            let prevQuoted = Self.jsQuote(prevObj as? String ?? "")
            let triggerJs = """
            (function() {
                var lnk = document.querySelector('#lnkupCaptcha');
                if (lnk) { setTimeout(function() { lnk.click(); }, 0); return 'clicked'; }
                if (typeof __doPostBack === 'function') { setTimeout(function() { __doPostBack('lnkupCaptcha', ''); }, 0); return 'postback'; }
                return 'missing';
            })()
            """
            self.evalJS(wv, triggerJs) { statusObj in
                let status = statusObj as? String ?? ""
                guard status == "clicked" || status == "postback" else {
                    finish(["ok": false, "message": "Reload button not available."])
                    return
                }
                let waitJs = """
                (function() {
                    var img = document.querySelector('#imgCaptcha');
                    if (!img) return false;
                    var src = img.getAttribute('src') || '';
                    return src.length > 0 && src !== \(prevQuoted) && img.complete && img.naturalWidth > 0;
                })()
                """
                self.pollCondition(wv, jsExpr: waitJs, timeout: 12, interval: 0.15) { changed in
                    let ok = (changed as? Bool) ?? ((changed as? NSNumber)?.boolValue ?? false)
                    guard ok else {
                        finish(["ok": false, "message": "CAPTCHA reload timed out."])
                        return
                    }
                    self.extractCaptchaPngBase64(wv, timeout: 5) { b64 in
                        if b64.isEmpty {
                            finish(["ok": false, "message": "Could not read reloaded CAPTCHA."])
                        } else {
                            finish(["ok": true, "captchaBase64": b64])
                        }
                    }
                }
            }
        }
    }

    private func handleSubmitLoginStep2(
        password: String,
        captchaText: String,
        result: SafeResult,
        done: @escaping () -> Void
    ) {
        var replied = false
        func finish(_ payload: [String: Any]) {
            guard !replied else { return }
            replied = true
            result.success(payload)
            done()
        }

        let wv = ensureWebView()
        let quotedPwd = Self.jsQuote(password)
        let quotedCap = Self.jsQuote(captchaText.trimmingCharacters(in: .whitespacesAndNewlines))
        let startGen = pageGen

        let submitJs = """
        (function() {
            var p = document.querySelector('#txtLoginPassword, input[name="txtLoginPassword"]');
            var c = document.querySelector('#txtcaptcha, input[name="txtcaptcha"]');
            var b = document.querySelector('#btnLogin, input[name="btnLogin"]');
            if (!p || !b) return 'missing';
            p.focus();
            p.value = \(quotedPwd);
            p.dispatchEvent(new Event('input', { bubbles: true }));
            p.dispatchEvent(new Event('change', { bubbles: true }));
            if (c) {
                c.value = \(quotedCap);
                c.dispatchEvent(new Event('input', { bubbles: true }));
                c.dispatchEvent(new Event('change', { bubbles: true }));
            }
            setTimeout(function() { b.click(); }, 0);
            return 'clicked';
        })()
        """
        evalJS(wv, submitJs) { action in
            guard (action as? String) == "clicked" else {
                finish([
                    "ok": false,
                    "errorCode": "parseError",
                    "message": "CUIMS password form missing."
                ])
                return
            }

            let deadline = Date().addingTimeInterval(25)
            func checkOutcome() {
                let js = """
                (function() {
                    var url = (window.location.href || '').toLowerCase();
                    if (url.indexOf('studenthome.aspx') >= 0) return 'home';
                    if (url.indexOf('landingpage.aspx') >= 0) return 'landing';
                    if (url.indexOf('error.html') >= 0) return 'error';
                    var body = (document.body && document.body.innerText || '').toLowerCase();
                    if (body.indexOf('invalid captcha') >= 0 || body.indexOf('wrong captcha') >= 0) return 'badcap';
                    if (body.indexOf('invalid user') >= 0 || body.indexOf('wrong password') >= 0 || body.indexOf('incorrect password') >= 0 || body.indexOf('invalid password') >= 0) return 'badcred';
                    if (url.indexOf('login.aspx') >= 0 && \(self.pageGen) > \(startGen)) {
                        var img = document.querySelector('#imgCaptcha');
                        if (img && img.complete && img.naturalWidth > 0) return 'login_retry';
                    }
                    return '';
                })()
                """
                self.evalJS(wv, js) { stateObj in
                    let state = stateObj as? String ?? ""
                    switch state {
                    case "home":
                        self.pollCondition(wv, jsExpr: "document.querySelectorAll('a.a-uims-nav').length > 0", timeout: 4) { _ in
                            self.readCookieHeader { header in
                                self.readDomState(wv) { url, html in
                                    finish(["ok": true, "finalUrl": url, "html": html, "cookieHeader": header])
                                }
                            }
                        }
                    case "landing":
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                            let navJs = """
                            (function() {
                                var b = document.querySelector('#bntNavigate, input[name="bntNavigate"]');
                                if (b) { b.click(); return 'clicked'; }
                                return 'missing';
                            })()
                            """
                            self.evalJS(wv, navJs) { _ in
                                let homeDeadline = Date().addingTimeInterval(20)
                                func waitHome() {
                                    self.evalJS(wv, "(window.location.href||'').toLowerCase().indexOf('studenthome.aspx')>=0 && document.querySelectorAll('a.a-uims-nav').length>0") { ready in
                                        let isReady = (ready as? Bool) ?? ((ready as? NSNumber)?.boolValue ?? false)
                                        if isReady || Date() >= homeDeadline {
                                            self.readCookieHeader { header in
                                                self.readDomState(wv) { url, html in
                                                    finish(["ok": true, "finalUrl": url, "html": html, "cookieHeader": header])
                                                }
                                            }
                                        } else {
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { waitHome() }
                                        }
                                    }
                                }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { waitHome() }
                            }
                        }
                    case "badcap", "login_retry":
                        self.extractCaptchaPngBase64(wv, timeout: 8) { b64 in
                            self.readDomState(wv) { url, html in
                                finish([
                                    "ok": false,
                                    "errorCode": "captchaRejected",
                                    "message": "Invalid CAPTCHA.",
                                    "captchaBase64": b64,
                                    "finalUrl": url,
                                    "html": html
                                ])
                            }
                        }
                    case "badcred":
                        self.readDomState(wv) { url, html in
                            finish([
                                "ok": false,
                                "errorCode": "invalidCredentials",
                                "message": "Invalid CUIMS UID or password.",
                                "finalUrl": url,
                                "html": html
                            ])
                        }
                    case "error":
                        self.readDomState(wv) { url, html in
                            finish([
                                "ok": false,
                                "errorCode": "portalDown",
                                "message": "CUIMS returned error.html during sign-in.",
                                "finalUrl": url,
                                "html": html
                            ])
                        }
                    default:
                        if Date() >= deadline {
                            self.readDomState(wv) { url, html in
                                finish([
                                    "ok": false,
                                    "errorCode": "timeout",
                                    "message": "Timed out waiting for CUIMS sign-in.",
                                    "finalUrl": url,
                                    "html": html
                                ])
                            }
                        } else {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { checkOutcome() }
                        }
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { checkOutcome() }
        }
    }

    private func handleFetchPage(
        path: String,
        waitForSelector: String?,
        extraWaitMs: Int,
        result: SafeResult,
        done: @escaping () -> Void
    ) {
        guard let url = resolvePinnedURL(path) else {
            result.success(["ok": false, "errorCode": "insecureConnection", "message": "Blocked non-allowlisted URL."])
            done()
            return
        }

        var replied = false
        func finish(_ payload: [String: Any]) {
            guard !replied else { return }
            replied = true
            result.success(payload)
            done()
        }

        let wv = ensureWebView()
        let ref = lastLoadedUrl.isEmpty ? "\(Self.baseURLString)/StudentHome.aspx" : lastLoadedUrl
        loadAndWait(wv, urlString: url, timeout: 25, referer: ref) { loaded, finishedUrl in
            func capture() {
                self.readCookieHeader { header in
                    self.readDomState(wv) { finalUrl, html in
                        finish([
                            "ok": loaded,
                            "finalUrl": finalUrl.isEmpty ? finishedUrl : finalUrl,
                            "html": html,
                            "cookieHeader": header
                        ])
                    }
                }
            }

            func waitExtra() {
                let safeExtra = max(0, min(extraWaitMs, 6000))
                if safeExtra > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(safeExtra) / 1000.0) { capture() }
                } else {
                    capture()
                }
            }

            let sel = waitForSelector?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let low = finishedUrl.lowercased()
            if !sel.isEmpty && !low.contains("error.html") && !low.contains("login.aspx") {
                let qSel = Self.jsQuote(sel)
                self.pollCondition(wv, jsExpr: "document.querySelectorAll(\(qSel)).length > 0", timeout: 5, interval: 0.18) { _ in
                    waitExtra()
                }
            } else {
                waitExtra()
            }
        }
    }

    private func handlePostWebMethod(
        path: String,
        jsonBody: String,
        result: SafeResult,
        done: @escaping () -> Void
    ) {
        guard let url = resolvePinnedURL(path) else {
            result.success(["ok": false, "errorCode": "insecureConnection", "message": "Blocked non-allowlisted WebMethod URL."])
            done()
            return
        }

        var replied = false
        func finish(_ payload: [String: Any]) {
            guard !replied else { return }
            replied = true
            result.success(payload)
            done()
        }

        let wv = ensureWebView()
        let reqId = asyncCounter
        asyncCounter += 1
        let qUrl = Self.jsQuote(url)
        let qBody = Self.jsQuote(jsonBody)
        let startJs = """
        (function() {
            window.__cupulseAsync = window.__cupulseAsync || {};
            window.__cupulseAsync[\(reqId)] = { done: false };
            fetch(\(qUrl), {
                method: 'POST',
                credentials: 'include',
                headers: {
                    'Content-Type': 'application/json; charset=UTF-8',
                    'X-Requested-With': 'XMLHttpRequest',
                    'Accept': 'application/json, text/javascript, */*; q=0.01'
                },
                body: \(qBody)
            }).then(function(r) {
                return r.text().then(function(t) {
                    window.__cupulseAsync[\(reqId)] = { done: true, ok: true, statusCode: r.status, body: t, finalUrl: r.url || \(qUrl) };
                });
            }).catch(function(e) {
                window.__cupulseAsync[\(reqId)] = { done: true, ok: false, error: String(e) };
            });
            return true;
        })()
        """
        evalJS(wv, startJs) { _ in
            let pollJs = """
            (function() {
                var s = window.__cupulseAsync && window.__cupulseAsync[\(reqId)];
                if (s && s.done) {
                    delete window.__cupulseAsync[\(reqId)];
                    return JSON.stringify(s);
                }
                return '';
            })()
            """
            self.pollCondition(wv, jsExpr: pollJs, timeout: 20, interval: 0.12) { raw in
                guard let str = raw as? String,
                      let data = str.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      (obj["done"] as? Bool) == true else {
                    finish(["ok": false, "errorCode": "timeout", "message": "WebMethod timed out."])
                    return
                }
                if (obj["ok"] as? Bool) == true {
                    finish([
                        "ok": true,
                        "statusCode": obj["statusCode"] as? Int ?? 200,
                        "body": obj["body"] as? String ?? "",
                        "finalUrl": obj["finalUrl"] as? String ?? url
                    ])
                } else {
                    finish([
                        "ok": false,
                        "errorCode": "networkError",
                        "message": obj["error"] as? String ?? "WebMethod failed."
                    ])
                }
            }
        }
    }

    private func handlePostForm(
        path: String,
        formBody: String,
        result: SafeResult,
        done: @escaping () -> Void
    ) {
        guard let url = resolvePinnedURL(path) else {
            result.success(["ok": false, "errorCode": "insecureConnection", "message": "Blocked non-allowlisted form URL."])
            done()
            return
        }

        var replied = false
        func finish(_ payload: [String: Any]) {
            guard !replied else { return }
            replied = true
            result.success(payload)
            done()
        }

        let wv = ensureWebView()
        let reqId = asyncCounter
        asyncCounter += 1
        let qUrl = Self.jsQuote(url)
        let qBody = Self.jsQuote(formBody)
        let startJs = """
        (function() {
            window.__cupulseAsync = window.__cupulseAsync || {};
            window.__cupulseAsync[\(reqId)] = { done: false };
            fetch(\(qUrl), {
                method: 'POST',
                credentials: 'include',
                headers: {
                    'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8'
                },
                body: \(qBody)
            }).then(function(r) {
                return r.text().then(function(t) {
                    window.__cupulseAsync[\(reqId)] = { done: true, ok: true, statusCode: r.status, body: t, finalUrl: r.url || \(qUrl) };
                });
            }).catch(function(e) {
                window.__cupulseAsync[\(reqId)] = { done: true, ok: false, error: String(e) };
            });
            return true;
        })()
        """
        evalJS(wv, startJs) { _ in
            let pollJs = """
            (function() {
                var s = window.__cupulseAsync && window.__cupulseAsync[\(reqId)];
                if (s && s.done) {
                    delete window.__cupulseAsync[\(reqId)];
                    return JSON.stringify(s);
                }
                return '';
            })()
            """
            self.pollCondition(wv, jsExpr: pollJs, timeout: 25, interval: 0.12) { raw in
                guard let str = raw as? String,
                      let data = str.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      (obj["done"] as? Bool) == true else {
                    finish(["ok": false, "errorCode": "timeout", "message": "Form postback timed out."])
                    return
                }
                if (obj["ok"] as? Bool) == true {
                    finish([
                        "ok": true,
                        "statusCode": obj["statusCode"] as? Int ?? 200,
                        "body": obj["body"] as? String ?? "",
                        "finalUrl": obj["finalUrl"] as? String ?? url
                    ])
                } else {
                    finish([
                        "ok": false,
                        "errorCode": "networkError",
                        "message": obj["error"] as? String ?? "Form postback failed."
                    ])
                }
            }
        }
    }

    private func handleSelectDropdownAndWait(
        selectCss: String,
        optionValue: String,
        waitMs: Int,
        result: SafeResult,
        done: @escaping () -> Void
    ) {
        var replied = false
        func finish(_ payload: [String: Any]) {
            guard !replied else { return }
            replied = true
            result.success(payload)
            done()
        }

        let wv = ensureWebView()
        let qSel = Self.jsQuote(selectCss)
        let qVal = Self.jsQuote(optionValue)
        let triggerJs = """
        (function() {
            var sel = document.querySelector(\(qSel));
            if (!sel) return 'missing';
            sel.value = \(qVal);
            sel.dispatchEvent(new Event('change', { bubbles: true }));
            if (typeof sel.onchange === 'function') {
                try { sel.onchange(); } catch (e) {}
            }
            return 'changed';
        })()
        """
        evalJS(wv, triggerJs) { status in
            guard (status as? String) == "changed" else {
                finish(["ok": false, "errorCode": "parseError", "message": "Dropdown not found."])
                return
            }
            let safeWait = Double(max(500, min(waitMs, 10000))) / 1000.0
            DispatchQueue.main.asyncAfter(deadline: .now() + safeWait) {
                let idleJs = """
                (function() {
                    try {
                        if (window.Sys && Sys.WebForms && Sys.WebForms.PageRequestManager) {
                            return !Sys.WebForms.PageRequestManager.getInstance().get_isInAsyncPostBack();
                        }
                    } catch (e) {}
                    return true;
                })()
                """
                self.pollCondition(wv, jsExpr: idleJs, timeout: 8, interval: 0.18) { _ in
                    self.readDomState(wv) { url, html in
                        finish(["ok": true, "finalUrl": url, "html": html])
                    }
                }
            }
        }
    }

    private func handleFetchBinary(path: String, result: SafeResult, done: @escaping () -> Void) {
        guard let url = resolvePinnedURL(path) else {
            result.success(["ok": false, "errorCode": "insecureConnection", "message": "Blocked non-allowlisted binary URL."])
            done()
            return
        }

        var replied = false
        func finish(_ payload: [String: Any]) {
            guard !replied else { return }
            replied = true
            result.success(payload)
            done()
        }

        let wv = ensureWebView()
        let reqId = asyncCounter
        asyncCounter += 1
        let qUrl = Self.jsQuote(url)
        let startJs = """
        (function() {
            window.__cupulseAsync = window.__cupulseAsync || {};
            window.__cupulseAsync[\(reqId)] = { done: false };
            fetch(\(qUrl), { credentials: 'include' }).then(function(r) {
                var rUrl = (r.url || '').toLowerCase();
                var ct = (r.headers.get('content-type') || '').toLowerCase();
                if (rUrl.indexOf('login.aspx') >= 0) {
                    window.__cupulseAsync[\(reqId)] = { done: true, ok: false, errorCode: 'sessionExpired', statusCode: r.status, error: 'Session expired.' };
                    return;
                }
                if (rUrl.indexOf('error.html') >= 0 || r.status >= 400) {
                    window.__cupulseAsync[\(reqId)] = { done: true, ok: false, errorCode: 'portalDown', statusCode: r.status, error: 'CUIMS returned HTTP ' + r.status + '.' };
                    return;
                }
                return r.arrayBuffer().then(function(buf) {
                    var bytes = new Uint8Array(buf);
                    if (bytes.byteLength === 0) {
                        window.__cupulseAsync[\(reqId)] = { done: true, ok: false, errorCode: 'portalDown', statusCode: r.status, error: 'Empty binary response.' };
                        return;
                    }
                    if (ct.indexOf('text/html') >= 0 || ct.indexOf('text/plain') >= 0) {
                        var snippet = '';
                        for (var k = 0; k < Math.min(bytes.byteLength, 4096); k++) snippet += String.fromCharCode(bytes[k]);
                        var low = snippet.toLowerCase();
                        var isLogin = low.indexOf('txtuserid') >= 0 || low.indexOf('txtloginpassword') >= 0;
                        window.__cupulseAsync[\(reqId)] = {
                            done: true,
                            ok: false,
                            errorCode: isLogin ? 'sessionExpired' : 'portalDown',
                            statusCode: r.status,
                            error: isLogin ? 'Session expired.' : 'Unexpected HTML response.'
                        };
                        return;
                    }
                    var bin = '';
                    for (var i = 0; i < bytes.byteLength; i += 0x8000) {
                        bin += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
                    }
                    window.__cupulseAsync[\(reqId)] = { done: true, ok: true, statusCode: r.status, base64: btoa(bin) };
                });
            }).catch(function(e) {
                window.__cupulseAsync[\(reqId)] = { done: true, ok: false, errorCode: 'networkError', error: String(e) };
            });
            return true;
        })()
        """
        evalJS(wv, startJs) { _ in
            let pollJs = """
            (function() {
                var s = window.__cupulseAsync && window.__cupulseAsync[\(reqId)];
                if (s && s.done) {
                    delete window.__cupulseAsync[\(reqId)];
                    return JSON.stringify(s);
                }
                return '';
            })()
            """
            self.pollCondition(wv, jsExpr: pollJs, timeout: 15, interval: 0.12) { raw in
                guard let str = raw as? String,
                      let data = str.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      (obj["done"] as? Bool) == true else {
                    finish(["ok": false, "errorCode": "timeout", "message": "Binary fetch timed out."])
                    return
                }
                if (obj["ok"] as? Bool) == true {
                    finish([
                        "ok": true,
                        "statusCode": obj["statusCode"] as? Int ?? 200,
                        "base64": obj["base64"] as? String ?? ""
                    ])
                } else {
                    finish([
                        "ok": false,
                        "statusCode": obj["statusCode"] as? Int ?? 0,
                        "errorCode": obj["errorCode"] as? String ?? "networkError",
                        "message": obj["error"] as? String ?? "Binary fetch failed."
                    ])
                }
            }
        }
    }

    private func handleDownloadLecturePlanPdf(
        courseCode: String,
        eventTarget: String,
        eventArg: String,
        result: SafeResult,
        done: @escaping () -> Void
    ) {
        var replied = false
        func finish(_ payload: [String: Any]) {
            guard !replied else { return }
            replied = true
            let errCode = payload["errorCode"] as? String ?? "ok"
            let status = payload["statusCode"] as? Int ?? 0
            let ct = payload["contentType"] as? String ?? ""
            let len = payload["byteLength"] as? Int ?? 0
            NSLog("CuimsWebView lpPdf: code=%@ status=%d ct=%@ bytes=%d", errCode, status, ct, len)
            result.success(payload)
            done()
        }

        let wv = ensureWebView()
        let reqId = asyncCounter
        asyncCounter += 1
        let qCode = Self.jsQuote(courseCode.trimmingCharacters(in: .whitespacesAndNewlines))
        let qTarget = Self.jsQuote(eventTarget.trimmingCharacters(in: .whitespacesAndNewlines))
        let qArg = Self.jsQuote(eventArg.trimmingCharacters(in: .whitespacesAndNewlines))
        let coursesUrl = "\(Self.baseURLString)/frmMyCourse.aspx"

        func executePostbackFetch() {
            let startJs = """
            (function() {
                window.__cupulseAsync = window.__cupulseAsync || {};
                window.__cupulseAsync[\(reqId)] = { done: false };

                function normCode(s) {
                    return String(s || '')
                        .trim()
                        .replace(/\\s*\\((?:T|P|L|PR|TH)\\)\\s*$/i, '')
                        .replace(/[-\\s]+(?:T|P|L)$/i, '')
                        .replace(/[\\s\\-]+/g, '')
                        .toLowerCase();
                }

                function hasTargetInDom(t) {
                    if (!t) return false;
                    var els = document.querySelectorAll('a, input, button');
                    for (var i = 0; i < els.length; i++) {
                        var el = els[i];
                        if ((el.getAttribute('name') || '') === t) return true;
                        var raw = (el.getAttribute('href') || '') + ' ' + (el.getAttribute('onclick') || '');
                        if (raw.indexOf("'" + t + "'") >= 0 || raw.indexOf('"' + t + '"') >= 0) return true;
                    }
                    return false;
                }

                function isPdfBytes(bytes) {
                    return bytes.length > 5 &&
                        bytes[0] === 0x25 && bytes[1] === 0x50 &&
                        bytes[2] === 0x44 && bytes[3] === 0x46 && bytes[4] === 0x2D;
                }

                function bytesToBase64(bytes) {
                    var bin = '';
                    for (var i = 0; i < bytes.byteLength; i += 0x8000) {
                        bin += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
                    }
                    return btoa(bin);
                }

                function extractPdfUrlFromHtml(htmlText) {
                    var patterns = [
                        /window\\.open\\s*\\(\\s*['"]([^'"]+\\.pdf(?:\\?[^'"]*)?)['"]/i,
                        /location\\.href\\s*=\\s*['"]([^'"]+\\.pdf(?:\\?[^'"]*)?)['"]/i,
                        /(?:href|src)\\s*=\\s*['"]([^'"]+\\.pdf(?:\\?[^'"]*)?)['"]/i
                    ];
                    for (var p = 0; p < patterns.length; p++) {
                        var m = htmlText.match(patterns[p]);
                        if (m && m[1]) {
                            try {
                                var resolved = new URL(m[1], window.location.href);
                                if (resolved.protocol === 'https:' && resolved.hostname.toLowerCase() === '\(Self.allowedHost)') {
                                    return resolved.href;
                                }
                            } catch (e) {}
                        }
                    }
                    return '';
                }

                try {
                    var curUrl = (window.location.href || '').toLowerCase();
                    if (curUrl.indexOf('login.aspx') >= 0) {
                        window.__cupulseAsync[\(reqId)] = { done: true, ok: false, errorCode: 'SESSION_EXPIRED', message: 'Session expired.' };
                        return true;
                    }
                    if (curUrl.indexOf('error.html') >= 0) {
                        window.__cupulseAsync[\(reqId)] = { done: true, ok: false, errorCode: 'HTTP_ERROR', message: 'CUIMS returned error.html.' };
                        return true;
                    }

                    var target = \(qTarget);
                    var arg = \(qArg);
                    if (target && !hasTargetInDom(target)) {
                        target = '';
                        arg = '';
                    }
                    if (!target) {
                        var wantNorm = normCode(\(qCode));
                        var rows = document.querySelectorAll('#ContentPlaceHolder1_gvMyCourses tr, table tr');
                        for (var r = 1; r < rows.length; r++) {
                            var tds = rows[r].querySelectorAll('td');
                            if (tds.length < 2) continue;
                            var matchedRow = false;
                            for (var c = 0; c < Math.min(tds.length, 3); c++) {
                                if (wantNorm && normCode(tds[c].innerText || tds[c].textContent || '') === wantNorm) {
                                    matchedRow = true;
                                    break;
                                }
                            }
                            if (!matchedRow) continue;
                            var links = rows[r].querySelectorAll('a, input, button');
                            for (var l = 0; l < links.length; l++) {
                                var el = links[l];
                                var rawAttr = (el.getAttribute('href') || '') + ' ' + (el.getAttribute('onclick') || '');
                                var m = rawAttr.match(/__doPostBack\\s*\\(\\s*'([^']+)'\\s*,\\s*'([^']*)'\\s*\\)/i);
                                if (m) {
                                    target = m[1];
                                    arg = m[2] || '';
                                    break;
                                }
                                var nm = (el.getAttribute('name') || '').trim();
                                var idl = (el.getAttribute('id') || '').toLowerCase();
                                if (nm && (idl.indexOf('btndownloadlp') >= 0 || nm.toLowerCase().indexOf('btndownloadlp') >= 0)) {
                                    target = nm;
                                    arg = '';
                                    break;
                                }
                            }
                            if (target) break;
                        }
                    }

                    if (!target) {
                        window.__cupulseAsync[\(reqId)] = {
                            done: true, ok: false, errorCode: 'NO_PDF_UPLOADED',
                            message: 'No lecture plan PDF uploaded for this course yet.'
                        };
                        return true;
                    }

                    var form = document.forms[0] || document.querySelector('form');
                    if (!form) {
                        window.__cupulseAsync[\(reqId)] = {
                            done: true, ok: false, errorCode: 'HTTP_ERROR',
                            message: 'Courses form not loaded.'
                        };
                        return true;
                    }

                    var params = new URLSearchParams();
                    var fields = form.querySelectorAll('input, select, textarea');
                    for (var f = 0; f < fields.length; f++) {
                        var fld = fields[f];
                        if (!fld.name || fld.disabled) continue;
                        if (fld.name === '__EVENTTARGET' || fld.name === '__EVENTARGUMENT') continue;
                        var tag = (fld.tagName || '').toLowerCase();
                        if (tag === 'input') {
                            var typ = (fld.getAttribute('type') || 'text').toLowerCase();
                            if (typ === 'submit' || typ === 'button' || typ === 'image' || typ === 'reset' || typ === 'file') continue;
                            if ((typ === 'checkbox' || typ === 'radio') && !fld.checked) continue;
                            params.append(fld.name, fld.value || '');
                        } else if (tag === 'select') {
                            if (fld.multiple) {
                                for (var o = 0; o < fld.options.length; o++) {
                                    if (fld.options[o].selected) params.append(fld.name, fld.options[o].value || '');
                                }
                            } else if (fld.selectedIndex >= 0 && fld.options[fld.selectedIndex]) {
                                params.append(fld.name, fld.options[fld.selectedIndex].value || '');
                            }
                        } else if (tag === 'textarea') {
                            params.append(fld.name, fld.value || '');
                        }
                    }
                    params.set('__EVENTTARGET', target);
                    params.set('__EVENTARGUMENT', arg || '');

                    var actionUrl = new URL(form.getAttribute('action') || 'frmMyCourse.aspx', window.location.href).href;
                    if (actionUrl.indexOf('https://\(Self.allowedHost)/') !== 0) {
                        window.__cupulseAsync[\(reqId)] = {
                            done: true, ok: false, errorCode: 'insecureConnection',
                            message: 'Blocked non-allowlisted form action.'
                        };
                        return true;
                    }

                    fetch(actionUrl, {
                        method: 'POST',
                        credentials: 'include',
                        redirect: 'follow',
                        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
                        body: params.toString()
                    }).then(function(resp) {
                        var ct = (resp.headers.get('content-type') || '').toLowerCase();
                        var rUrl = (resp.url || '').toLowerCase();
                        if (rUrl.indexOf('login.aspx') >= 0) {
                            window.__cupulseAsync[\(reqId)] = {
                                done: true, ok: false, errorCode: 'SESSION_EXPIRED',
                                statusCode: resp.status, contentType: ct, byteLength: 0,
                                message: 'Session expired.'
                            };
                            return;
                        }
                        if (rUrl.indexOf('error.html') >= 0) {
                            window.__cupulseAsync[\(reqId)] = {
                                done: true, ok: false, errorCode: 'HTTP_ERROR',
                                statusCode: resp.status, contentType: ct, byteLength: 0,
                                message: 'CUIMS returned error.html (HTTP ' + resp.status + ').'
                            };
                            return;
                        }
                        return resp.arrayBuffer().then(function(buf) {
                            var bytes = new Uint8Array(buf);
                            if (isPdfBytes(bytes)) {
                                window.__cupulseAsync[\(reqId)] = {
                                    done: true, ok: true, statusCode: resp.status,
                                    contentType: ct, byteLength: bytes.byteLength,
                                    base64: bytesToBase64(bytes)
                                };
                                return;
                            }
                            if (resp.status >= 400) {
                                window.__cupulseAsync[\(reqId)] = {
                                    done: true, ok: false, errorCode: 'HTTP_ERROR',
                                    statusCode: resp.status, contentType: ct, byteLength: bytes.byteLength,
                                    message: 'HTTP ' + resp.status + ' (' + (ct || 'unknown') + ', ' + bytes.byteLength + ' B).'
                                };
                                return;
                            }
                            var snippetBytes = bytes.subarray(0, Math.min(bytes.byteLength, 24576));
                            var htmlText = '';
                            try {
                                htmlText = new TextDecoder('utf-8').decode(snippetBytes);
                            } catch (e) {
                                for (var i = 0; i < snippetBytes.length; i++) htmlText += String.fromCharCode(snippetBytes[i]);
                            }
                            var lowHtml = htmlText.toLowerCase();
                            if (lowHtml.indexOf('txtuserid') >= 0 || lowHtml.indexOf('txtloginpassword') >= 0) {
                                window.__cupulseAsync[\(reqId)] = {
                                    done: true, ok: false, errorCode: 'SESSION_EXPIRED',
                                    statusCode: resp.status, contentType: ct, byteLength: bytes.byteLength,
                                    message: 'Session expired.'
                                };
                                return;
                            }
                            var nestedPdf = extractPdfUrlFromHtml(htmlText);
                            if (nestedPdf) {
                                return fetch(nestedPdf, { credentials: 'include', redirect: 'follow' }).then(function(pResp) {
                                    var pct = (pResp.headers.get('content-type') || '').toLowerCase();
                                    return pResp.arrayBuffer().then(function(pBuf) {
                                        var pBytes = new Uint8Array(pBuf);
                                        if (isPdfBytes(pBytes)) {
                                            window.__cupulseAsync[\(reqId)] = {
                                                done: true, ok: true, statusCode: pResp.status,
                                                contentType: pct, byteLength: pBytes.byteLength,
                                                base64: bytesToBase64(pBytes)
                                            };
                                        } else {
                                            window.__cupulseAsync[\(reqId)] = {
                                                done: true, ok: false, errorCode: 'NO_PDF_UPLOADED',
                                                statusCode: pResp.status, contentType: pct, byteLength: pBytes.byteLength,
                                                message: 'No valid PDF returned (HTTP ' + pResp.status + ', ' + (pct || 'unknown') + ', ' + pBytes.byteLength + ' B).'
                                            };
                                        }
                                    });
                                });
                            }
                            var noPdfSignal = lowHtml.indexOf('not uploaded') >= 0 ||
                                lowHtml.indexOf('no lecture plan') >= 0 ||
                                lowHtml.indexOf('no record') >= 0 ||
                                lowHtml.indexOf('file not found') >= 0 ||
                                lowHtml.indexOf('alert(') >= 0;
                            window.__cupulseAsync[\(reqId)] = {
                                done: true, ok: false,
                                errorCode: noPdfSignal ? 'NO_PDF_UPLOADED' : 'HTTP_ERROR',
                                statusCode: resp.status, contentType: ct, byteLength: bytes.byteLength,
                                message: noPdfSignal
                                    ? 'No lecture plan PDF uploaded for this course yet.'
                                    : 'CUIMS returned ' + (ct || 'HTML') + ' instead of PDF (HTTP ' + resp.status + ', ' + bytes.byteLength + ' B).'
                            };
                        });
                    }).catch(function(e) {
                        window.__cupulseAsync[\(reqId)] = {
                            done: true, ok: false, errorCode: 'HTTP_ERROR',
                            statusCode: 0, contentType: '', byteLength: 0,
                            message: 'PDF download failed.'
                        };
                    });
                } catch (err) {
                    window.__cupulseAsync[\(reqId)] = {
                        done: true, ok: false, errorCode: 'HTTP_ERROR',
                        statusCode: 0, contentType: '', byteLength: 0,
                        message: 'PDF request error.'
                    };
                }
                return true;
            })()
            """

            evalJS(wv, startJs) { _ in
                let pollJs = """
                (function() {
                    var s = window.__cupulseAsync && window.__cupulseAsync[\(reqId)];
                    if (s && s.done) {
                        delete window.__cupulseAsync[\(reqId)];
                        return JSON.stringify(s);
                    }
                    return '';
                })()
                """
                self.pollCondition(wv, jsExpr: pollJs, timeout: 22, interval: 0.15) { raw in
                    guard let str = raw as? String,
                          let data = str.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          (obj["done"] as? Bool) == true else {
                        finish(["ok": false, "errorCode": "timeout", "message": "Lecture plan download timed out."])
                        return
                    }
                    if (obj["ok"] as? Bool) == true {
                        finish([
                            "ok": true,
                            "statusCode": obj["statusCode"] as? Int ?? 200,
                            "contentType": obj["contentType"] as? String ?? "application/pdf",
                            "byteLength": obj["byteLength"] as? Int ?? 0,
                            "base64": obj["base64"] as? String ?? ""
                        ])
                    } else {
                        finish([
                            "ok": false,
                            "errorCode": obj["errorCode"] as? String ?? "HTTP_ERROR",
                            "statusCode": obj["statusCode"] as? Int ?? 0,
                            "contentType": obj["contentType"] as? String ?? "",
                            "byteLength": obj["byteLength"] as? Int ?? 0,
                            "message": obj["message"] as? String ?? "Could not download lecture plan PDF."
                        ])
                    }
                }
            }
        }

        let curUrl = wv.url?.absoluteString.lowercased() ?? ""
        if curUrl.contains("frmmycourse.aspx") && !curUrl.contains("error.html") && !curUrl.contains("login.aspx") {
            pollCondition(
                wv,
                jsExpr: "!!document.querySelector('#ContentPlaceHolder1_gvMyCourses, a[id*=\"btnDownloadLP\"], input[name*=\"btnDownloadLP\"]')",
                timeout: 6,
                interval: 0.18
            ) { _ in
                executePostbackFetch()
            }
        } else {
            loadAndWait(wv, urlString: coursesUrl, timeout: 20, referer: "\(Self.baseURLString)/StudentHome.aspx") { loaded, finishedUrl in
                let low = finishedUrl.lowercased()
                guard loaded else {
                    finish(["ok": false, "errorCode": "timeout", "message": "Courses page did not load."])
                    return
                }
                if low.contains("login.aspx") {
                    finish(["ok": false, "errorCode": "SESSION_EXPIRED", "message": "Session expired."])
                    return
                }
                if low.contains("error.html") {
                    finish(["ok": false, "errorCode": "HTTP_ERROR", "message": "CUIMS returned error.html."])
                    return
                }
                self.pollCondition(
                    wv,
                    jsExpr: "!!document.querySelector('#ContentPlaceHolder1_gvMyCourses, a[id*=\"btnDownloadLP\"], input[name*=\"btnDownloadLP\"]')",
                    timeout: 8,
                    interval: 0.18
                ) { _ in
                    executePostbackFetch()
                }
            }
        }
    }

    private func handleHydrateCookies(cookieHeader: String, result: SafeResult, done: @escaping () -> Void) {
        let store = WKWebsiteDataStore.default().httpCookieStore
        let pairs = cookieHeader.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        let group = DispatchGroup()
        for pair in pairs {
            guard let eq = pair.firstIndex(of: "=") else { continue }
            let name = String(pair[..<eq]).trimmingCharacters(in: .whitespaces)
            let value = String(pair[pair.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !value.isEmpty else { continue }
            let props: [HTTPCookiePropertyKey: Any] = [
                .domain: Self.allowedHost,
                .path: "/",
                .name: name,
                .value: value,
                .secure: "TRUE"
            ]
            if let cookie = HTTPCookie(properties: props) {
                group.enter()
                store.setCookie(cookie) {
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) {
            result.success(true)
            done()
        }
    }

    private func handleClearSession(result: SafeResult, done: @escaping () -> Void) {
        lastLoadedUrl = "\(Self.baseURLString)/StudentHome.aspx"
        onNextPageFinished = nil
        clearCuimsCookies {
            let types: Set<String> = [
                WKWebsiteDataTypeCookies,
                WKWebsiteDataTypeLocalStorage,
                WKWebsiteDataTypeSessionStorage
            ]
            WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {
                self.webView?.loadHTMLString("", baseURL: nil)
                result.success(true)
                done()
            }
        }
    }
}

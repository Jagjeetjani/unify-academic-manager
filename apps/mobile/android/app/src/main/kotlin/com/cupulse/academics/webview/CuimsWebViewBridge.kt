package com.cupulse.academics.webview

import android.content.Context
import android.net.Uri
import android.net.http.SslError
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.webkit.CookieManager
import android.webkit.SslErrorHandler
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import org.json.JSONTokener
import java.io.ByteArrayInputStream
import java.util.ArrayDeque
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

/**
 * Hardened, off-screen Android Chromium WebView bridge for CUIMS (`students.cuchd.in`).
 *
 * Security invariants:
 * - Zero external domains allowed (strict HTTPS host pinning on both navigation & subresources).
 * - Trackers, analytics, and heavy font/media assets are blocked with 204 No Content.
 * - Zero SSL error bypasses (`handler.cancel()` always).
 * - Zero `@JavascriptInterface` exposure; zero password/cookie/token logging.
 * - All commands are strictly serialized (FIFO) on the Android main thread.
 */
class CuimsWebViewBridge(private val appContext: Context) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "com.cupulse.academics/cuims_webview"
        private const val ALLOWED_HOST = "students.cuchd.in"
        private const val BASE_URL = "https://students.cuchd.in"

        private val BLOCKED_EXTENSIONS = listOf(
            ".woff2", ".woff", ".ttf", ".eot", ".otf",
            ".mp4", ".mp3", ".webm", ".avi", ".mov", ".m4a",
        )
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val queue = ArrayDeque<Pair<Long, (() -> Unit) -> Unit>>()
    private var busy = false

    private var webView: WebView? = null
    private val pageGen = AtomicInteger(0)
    private var onNextPageFinished: ((String) -> Unit)? = null
    private val asyncCounter = AtomicInteger(1)
    private var lastLoadedUrl: String = "$BASE_URL/StudentHome.aspx"

    /** Ensures every MethodChannel result is answered at most once (zero double-reply crashes). */
    private class SafeResult(private val delegate: MethodChannel.Result) {
        private val answered = AtomicBoolean(false)
        fun success(value: Any?) {
            if (answered.compareAndSet(false, true)) {
                delegate.success(value)
            }
        }
        fun notImplemented() {
            if (answered.compareAndSet(false, true)) {
                delegate.notImplemented()
            }
        }
    }

    private fun empty204(): WebResourceResponse = WebResourceResponse(
        "text/plain",
        "utf-8",
        204,
        "No Content",
        emptyMap(),
        ByteArrayInputStream(ByteArray(0)),
    )

    private fun isAllowedUri(uri: Uri?): Boolean {
        if (uri == null) return false
        val scheme = uri.scheme?.lowercase() ?: return false
        val host = uri.host?.lowercase() ?: return false
        return scheme == "https" && host == ALLOWED_HOST
    }

    private fun resolvePinnedUrl(pathOrUrl: String): String? {
        val trimmed = pathOrUrl.trim()
        if (trimmed.isEmpty()) return null
        val full = when {
            trimmed.startsWith("/") && !trimmed.startsWith("//") -> "$BASE_URL$trimmed"
            trimmed.startsWith("https://$ALLOWED_HOST/") || trimmed == "https://$ALLOWED_HOST" -> trimmed
            else -> return null
        }
        val uri = Uri.parse(full)
        return if (isAllowedUri(uri)) full else null
    }

    private fun ensureWebView(): WebView {
        webView?.let { return it }
        val wv = WebView(appContext)
        wv.layout(0, 0, 480, 800)
        wv.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            databaseEnabled = false
            allowFileAccess = false
            allowContentAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            setSupportMultipleWindows(false)
            cacheMode = WebSettings.LOAD_DEFAULT
            javaScriptCanOpenWindowsAutomatically = false
            mediaPlaybackRequiresUserGesture = true
            loadsImagesAutomatically = true
            blockNetworkImage = false
        }
        wv.onResume()
        wv.resumeTimers()
        val cm = CookieManager.getInstance()
        cm.setAcceptCookie(true)
        cm.setAcceptThirdPartyCookies(wv, false)

        wv.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(
                view: WebView?,
                request: WebResourceRequest?,
            ): Boolean {
                val uri = request?.url
                return !isAllowedUri(uri)
            }

            override fun shouldInterceptRequest(
                view: WebView?,
                request: WebResourceRequest?,
            ): WebResourceResponse? {
                val uri = request?.url ?: return empty204()
                val scheme = uri.scheme?.lowercase()
                if (scheme == "data" || scheme == "blob" || scheme == "about") {
                    return null
                }
                if (!isAllowedUri(uri)) {
                    return empty204()
                }
                val path = (uri.path ?: "").lowercase()
                if (BLOCKED_EXTENSIONS.any { path.endsWith(it) }) {
                    return empty204()
                }
                return null
            }

            override fun onReceivedSslError(
                view: WebView?,
                handler: SslErrorHandler?,
                error: SslError?,
            ) {
                // Strict TLS: never bypass certificate validation errors.
                handler?.cancel()
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                super.onPageFinished(view, url)
                pageGen.incrementAndGet()
                if (url != null && url.startsWith("https://$ALLOWED_HOST/") && !url.lowercase().contains("error.html")) {
                    lastLoadedUrl = url
                }
                val cb = onNextPageFinished
                if (cb != null && url != null && url != "about:blank") {
                    onNextPageFinished = null
                    cb(url)
                }
            }
        }
        webView = wv
        return wv
    }

    override fun onMethodCall(call: MethodCall, rawResult: MethodChannel.Result) {
        val safeResult = SafeResult(rawResult)
        val timeoutMs = when (call.method) {
            "startLoginStep1", "submitLoginStep2" -> 65_000L
            "getCookies", "hydrateCookies", "clearSession" -> 10_000L
            else -> 40_000L
        }
        enqueue(timeoutMs, safeResult) { done ->
            when (call.method) {
                "startLoginStep1" -> {
                    val uid = call.argument<String>("uid") ?: ""
                    handleStartLoginStep1(uid, safeResult, done)
                }
                "reloadCaptcha" -> handleReloadCaptcha(safeResult, done)
                "submitLoginStep2" -> {
                    val password = call.argument<String>("password") ?: ""
                    val captchaText = call.argument<String>("captchaText") ?: ""
                    handleSubmitLoginStep2(password, captchaText, safeResult, done)
                }
                "fetchPage" -> {
                    val path = call.argument<String>("path") ?: ""
                    val waitForSelector = call.argument<String>("waitForSelector")
                    val extraWaitMs = call.argument<Int>("extraWaitMs") ?: 0
                    handleFetchPage(path, waitForSelector, extraWaitMs, safeResult, done)
                }
                "postWebMethod" -> {
                    val path = call.argument<String>("path") ?: ""
                    val jsonBody = call.argument<String>("jsonBody") ?: "{}"
                    handlePostWebMethod(path, jsonBody, safeResult, done)
                }
                "postForm" -> {
                    val path = call.argument<String>("path") ?: ""
                    val formBody = call.argument<String>("formBody") ?: ""
                    handlePostForm(path, formBody, safeResult, done)
                }
                "selectDropdownAndWait" -> {
                    val selectCss = call.argument<String>("selectCss") ?: ""
                    val optionValue = call.argument<String>("optionValue") ?: ""
                    val waitMs = call.argument<Int>("waitMs") ?: 2500
                    handleSelectDropdownAndWait(selectCss, optionValue, waitMs, safeResult, done)
                }
                "fetchBinary" -> {
                    val path = call.argument<String>("path") ?: ""
                    handleFetchBinary(path, safeResult, done)
                }
                "downloadLecturePlanPdf" -> {
                    val courseCode = call.argument<String>("courseCode") ?: ""
                    val eventTarget = call.argument<String>("eventTarget") ?: ""
                    val eventArg = call.argument<String>("eventArg") ?: ""
                    handleDownloadLecturePlanPdf(courseCode, eventTarget, eventArg, safeResult, done)
                }
                "hydrateCookies" -> {
                    val cookieHeader = call.argument<String>("cookieHeader") ?: ""
                    handleHydrateCookies(cookieHeader, safeResult, done)
                }
                "getCookies" -> {
                    val cookies = CookieManager.getInstance().getCookie(BASE_URL) ?: ""
                    safeResult.success(cookies)
                    done()
                }
                "clearSession" -> {
                    lastLoadedUrl = "$BASE_URL/StudentHome.aspx"
                    val cm = CookieManager.getInstance()
                    cm.removeAllCookies {
                        cm.flush()
                        webView?.loadUrl("about:blank")
                        safeResult.success(true)
                        done()
                    }
                }
                else -> {
                    safeResult.notImplemented()
                    done()
                }
            }
        }
    }

    private fun enqueue(
        timeoutMs: Long,
        safeResult: SafeResult,
        task: (done: () -> Unit) -> Unit,
    ) {
        mainHandler.post {
            queue.addLast(Pair(timeoutMs) { done ->
                val watchdog = Runnable {
                    onNextPageFinished = null
                    safeResult.success(
                        mapOf(
                            "ok" to false,
                            "errorCode" to "timeout",
                            "message" to "WebView command timed out.",
                        ),
                    )
                    done()
                }
                mainHandler.postDelayed(watchdog, timeoutMs)
                task {
                    mainHandler.removeCallbacks(watchdog)
                    done()
                }
            })
            drain()
        }
    }

    private fun drain() {
        if (busy) return
        val next = queue.pollFirst() ?: return
        busy = true
        val released = AtomicBoolean(false)
        next.second {
            if (released.compareAndSet(false, true)) {
                mainHandler.post {
                    busy = false
                    drain()
                }
            }
        }
    }

    private fun evalDecoded(
        wv: WebView,
        js: String,
        timeoutMs: Long = 3_500L,
        cb: (Any?) -> Unit,
    ) {
        val fired = AtomicBoolean(false)
        val fallback = Runnable {
            if (fired.compareAndSet(false, true)) {
                Log.w("CuimsWebView", "evalDecoded fallback fired after ${timeoutMs}ms")
                cb(null)
            }
        }
        mainHandler.postDelayed(fallback, timeoutMs)
        try {
            wv.evaluateJavascript(js) { raw ->
                mainHandler.removeCallbacks(fallback)
                if (!fired.compareAndSet(false, true)) return@evaluateJavascript
                if (raw == null || raw == "null") {
                    cb(null)
                } else {
                    try {
                        cb(JSONTokener(raw).nextValue())
                    } catch (_: Throwable) {
                        cb(raw)
                    }
                }
            }
        } catch (t: Throwable) {
            mainHandler.removeCallbacks(fallback)
            Log.w("CuimsWebView", "evalDecoded threw: ${t.javaClass.simpleName}")
            if (fired.compareAndSet(false, true)) {
                cb(null)
            }
        }
    }

    private fun pollCondition(
        wv: WebView,
        jsExpr: String,
        timeoutMs: Long,
        intervalMs: Long = 150L,
        onResult: (Any?) -> Unit,
    ) {
        val deadline = System.currentTimeMillis() + timeoutMs
        fun step() {
            evalDecoded(wv, jsExpr) { value ->
                val ready = when (value) {
                    is Boolean -> value
                    is String -> value.isNotEmpty()
                    is JSONObject -> true
                    else -> value != null
                }
                if (ready || System.currentTimeMillis() >= deadline) {
                    onResult(value)
                } else {
                    mainHandler.postDelayed({ step() }, intervalMs)
                }
            }
        }
        step()
    }

    private fun loadAndWait(
        wv: WebView,
        url: String,
        timeoutMs: Long,
        headers: Map<String, String> = emptyMap(),
        onLoaded: (Boolean, String) -> Unit,
    ) {
        val replied = AtomicBoolean(false)
        val timeout = Runnable {
            if (replied.compareAndSet(false, true)) {
                onNextPageFinished = null
                onLoaded(false, wv.url ?: url)
            }
        }
        onNextPageFinished = { finishedUrl ->
            if (replied.compareAndSet(false, true)) {
                mainHandler.removeCallbacks(timeout)
                onLoaded(true, finishedUrl)
            }
        }
        mainHandler.postDelayed(timeout, timeoutMs)
        if (headers.isNotEmpty()) {
            wv.loadUrl(url, headers)
        } else {
            wv.loadUrl(url)
        }
    }

    private fun extractCaptchaPngBase64(wv: WebView, timeoutMs: Long = 10_000L, cb: (String) -> Unit) {
        val readyJs = """
            (function() {
                var img = document.querySelector('#imgCaptcha');
                return !!(img && img.complete && img.naturalWidth > 0 && img.naturalHeight > 0);
            })()
        """.trimIndent()
        pollCondition(wv, readyJs, timeoutMs, 120L) { ok ->
            if (ok != true) {
                cb("")
                return@pollCondition
            }
            // Lossless canvas PNG export avoids any duplicate GET to GenerateCaptcha.aspx.
            val capJs = """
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
            """.trimIndent()
            evalDecoded(wv, capJs) { v ->
                cb((v as? String) ?: "")
            }
        }
    }

    private fun readDomState(wv: WebView, cb: (String, String) -> Unit) {
        val js = """
            (function() {
                return JSON.stringify({
                    url: window.location.href || '',
                    html: document.documentElement ? document.documentElement.outerHTML : ''
                });
            })()
        """.trimIndent()
        evalDecoded(wv, js, timeoutMs = 6_000L) { value ->
            try {
                val obj = when (value) {
                    is JSONObject -> value
                    is String -> JSONObject(value)
                    else -> JSONObject()
                }
                cb(obj.optString("url", wv.url ?: ""), obj.optString("html", ""))
            } catch (_: Throwable) {
                cb(wv.url ?: "", "")
            }
        }
    }

    private fun clearCookiesWithTimeout(timeoutMs: Long = 3_500L, onDone: () -> Unit) {
        val fired = AtomicBoolean(false)
        val fallback = Runnable {
            if (fired.compareAndSet(false, true)) {
                onDone()
            }
        }
        mainHandler.postDelayed(fallback, timeoutMs)
        val cm = CookieManager.getInstance()
        try {
            cm.removeAllCookies {
                mainHandler.removeCallbacks(fallback)
                try {
                    cm.flush()
                } catch (_: Throwable) {}
                if (fired.compareAndSet(false, true)) {
                    onDone()
                }
            }
        } catch (_: Throwable) {
            mainHandler.removeCallbacks(fallback)
            if (fired.compareAndSet(false, true)) {
                onDone()
            }
        }
    }

    private fun handleStartLoginStep1(
        uid: String,
        result: SafeResult,
        done: () -> Unit,
    ) {
        val replied = AtomicBoolean(false)
        fun finish(payload: Map<String, Any?>) {
            if (replied.compareAndSet(false, true)) {
                result.success(payload)
                done()
            }
        }

        val wv = ensureWebView()
        wv.onResume()
        wv.resumeTimers()
        wv.stopLoading()
        onNextPageFinished = null
        clearCookiesWithTimeout {
            loadAndWait(wv, "$BASE_URL/Login.aspx", 25_000L) { loaded, _ ->
                Log.d("CuimsWebView", "step1: loaded=$loaded")
                pollCondition(
                    wv,
                    "!!document.querySelector('#txtUserId, input[name=\"txtUserId\"]')",
                    12_000L,
                ) { found ->
                    Log.d("CuimsWebView", "step1: uidInput=$found")
                    if (found != true) {
                        readDomState(wv) { url, html ->
                            finish(
                                mapOf(
                                    "ok" to false,
                                    "errorCode" to "parseError",
                                    "message" to "CUIMS login page did not load UID field.",
                                    "finalUrl" to url,
                                    "html" to html,
                                ),
                            )
                        }
                        return@pollCondition
                    }
                    val quotedUid = JSONObject.quote(uid.trim())
                    // Defer click via setTimeout so evaluateJavascript replies before navigation tears down JS context.
                    val submitStep1Js = """
                        (function() {
                            var inp = document.querySelector('#txtUserId, input[name="txtUserId"]');
                            if (!inp) return 'missing';
                            inp.focus();
                            inp.value = $quotedUid;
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
                    """.trimIndent()
                    val startGen = pageGen.get()
                    evalDecoded(wv, submitStep1Js) { action ->
                        Log.d("CuimsWebView", "step1: submit=$action")
                        if (action != "clicked" && action != "submitted") {
                            finish(
                                mapOf(
                                    "ok" to false,
                                    "errorCode" to "parseError",
                                    "message" to "Could not submit CUIMS UID step.",
                                ),
                            )
                            return@evalDecoded
                        }
                        // Wait for Step 2 navigation (password/CAPTCHA or invalid-UID message).
                        val deadline = System.currentTimeMillis() + 20_000L
                        fun waitStep2() {
                            val jsCheck = """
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
                                    if (url.toLowerCase().indexOf('identifier1=') >= 0 && ${pageGen.get()} > $startGen) return 'step2';
                                    return '';
                                })()
                            """.trimIndent()
                            evalDecoded(wv, jsCheck) { status ->
                                when (status) {
                                    "step2" -> {
                                        Log.d("CuimsWebView", "step2: detected")
                                        extractCaptchaPngBase64(wv, 10_000L) { b64 ->
                                            Log.d("CuimsWebView", "step2: captchaLen=${b64.length}")
                                            readDomState(wv) { url, html ->
                                                Log.d("CuimsWebView", "step2: domLen=${html.length}")
                                                finish(
                                                    mapOf(
                                                        "ok" to true,
                                                        "captchaBase64" to b64,
                                                        "step2Url" to url,
                                                        "html" to html,
                                                    ),
                                                )
                                            }
                                        }
                                    }
                                    "baduid" -> {
                                        readDomState(wv) { url, html ->
                                            finish(
                                                mapOf(
                                                    "ok" to false,
                                                    "errorCode" to "invalidCredentials",
                                                    "message" to "CUIMS UID not recognized. Check your UID and try again.",
                                                    "finalUrl" to url,
                                                    "html" to html,
                                                ),
                                            )
                                        }
                                    }
                                    else -> {
                                        if (System.currentTimeMillis() >= deadline) {
                                            readDomState(wv) { url, html ->
                                                finish(
                                                    mapOf(
                                                        "ok" to false,
                                                        "errorCode" to "timeout",
                                                        "message" to "Timed out waiting for CUIMS password screen.",
                                                        "finalUrl" to url,
                                                        "html" to html,
                                                    ),
                                                )
                                            }
                                        } else {
                                            mainHandler.postDelayed({ waitStep2() }, 180L)
                                        }
                                    }
                                }
                            }
                        }
                        mainHandler.postDelayed({ waitStep2() }, 400L)
                    }
                }
            }
        }
    }

    private fun handleReloadCaptcha(result: SafeResult, done: () -> Unit) {
        val replied = AtomicBoolean(false)
        fun finish(payload: Map<String, Any?>) {
            if (replied.compareAndSet(false, true)) {
                result.success(payload)
                done()
            }
        }

        val wv = ensureWebView()
        evalDecoded(wv, "(function(){var i=document.querySelector('#imgCaptcha');return i?i.getAttribute('src')||'':'';})()") { prevSrcObj ->
            val prevSrc = (prevSrcObj as? String) ?: ""
            val prevQuoted = JSONObject.quote(prevSrc)
            val triggerJs = """
                (function() {
                    var lnk = document.querySelector('#lnkupCaptcha');
                    if (lnk) { setTimeout(function() { lnk.click(); }, 0); return 'clicked'; }
                    if (typeof __doPostBack === 'function') { setTimeout(function() { __doPostBack('lnkupCaptcha', ''); }, 0); return 'postback'; }
                    return 'missing';
                })()
            """.trimIndent()
            evalDecoded(wv, triggerJs) { status ->
                if (status != "clicked" && status != "postback") {
                    finish(mapOf("ok" to false, "message" to "Reload button not available."))
                    return@evalDecoded
                }
                val waitChangeJs = """
                    (function() {
                        var img = document.querySelector('#imgCaptcha');
                        if (!img) return false;
                        var src = img.getAttribute('src') || '';
                        return src.length > 0 && src !== $prevQuoted && img.complete && img.naturalWidth > 0;
                    })()
                """.trimIndent()
                pollCondition(wv, waitChangeJs, 12_000L, 150L) { changed ->
                    if (changed != true) {
                        finish(mapOf("ok" to false, "message" to "CAPTCHA reload timed out."))
                        return@pollCondition
                    }
                    extractCaptchaPngBase64(wv, 5_000L) { b64 ->
                        if (b64.isEmpty()) {
                            finish(mapOf("ok" to false, "message" to "Could not read reloaded CAPTCHA."))
                        } else {
                            finish(mapOf("ok" to true, "captchaBase64" to b64))
                        }
                    }
                }
            }
        }
    }

    private fun handleSubmitLoginStep2(
        password: String,
        captchaText: String,
        result: SafeResult,
        done: () -> Unit,
    ) {
        val replied = AtomicBoolean(false)
        fun finish(payload: Map<String, Any?>) {
            if (replied.compareAndSet(false, true)) {
                result.success(payload)
                done()
            }
        }

        val wv = ensureWebView()
        val quotedPwd = JSONObject.quote(password)
        val quotedCap = JSONObject.quote(captchaText.trim())
        val startGen = pageGen.get()
        // Never log or echo password anywhere.
        val submitJs = """
            (function() {
                var p = document.querySelector('#txtLoginPassword, input[name="txtLoginPassword"]');
                var c = document.querySelector('#txtcaptcha, input[name="txtcaptcha"]');
                var b = document.querySelector('#btnLogin, input[name="btnLogin"]');
                if (!p || !b) return 'missing';
                p.focus();
                p.value = $quotedPwd;
                p.dispatchEvent(new Event('input', { bubbles: true }));
                p.dispatchEvent(new Event('change', { bubbles: true }));
                if (c) {
                    c.value = $quotedCap;
                    c.dispatchEvent(new Event('input', { bubbles: true }));
                    c.dispatchEvent(new Event('change', { bubbles: true }));
                }
                setTimeout(function() { b.click(); }, 0);
                return 'clicked';
            })()
        """.trimIndent()

        evalDecoded(wv, submitJs) { action ->
            Log.d("CuimsWebView", "step2: submit=$action")
            if (action != "clicked") {
                finish(
                    mapOf(
                        "ok" to false,
                        "errorCode" to "parseError",
                        "message" to "CUIMS password form missing.",
                    ),
                )
                return@evalDecoded
            }
            val deadline = System.currentTimeMillis() + 25_000L
            fun checkOutcome() {
                val js = """
                    (function() {
                        var url = (window.location.href || '').toLowerCase();
                        if (url.indexOf('studenthome.aspx') >= 0) return 'home';
                        if (url.indexOf('landingpage.aspx') >= 0) return 'landing';
                        if (url.indexOf('error.html') >= 0) return 'error';
                        var body = (document.body && document.body.innerText || '').toLowerCase();
                        if (body.indexOf('invalid captcha') >= 0 || body.indexOf('wrong captcha') >= 0) return 'badcap';
                        if (body.indexOf('invalid user') >= 0 || body.indexOf('wrong password') >= 0 || body.indexOf('incorrect password') >= 0 || body.indexOf('invalid password') >= 0) return 'badcred';
                        if (url.indexOf('login.aspx') >= 0 && ${pageGen.get()} > $startGen) {
                            var img = document.querySelector('#imgCaptcha');
                            if (img && img.complete && img.naturalWidth > 0) return 'login_retry';
                        }
                        return '';
                    })()
                """.trimIndent()
                evalDecoded(wv, js) { state ->
                    when (state) {
                        "home" -> {
                            pollCondition(wv, "document.querySelectorAll('a.a-uims-nav').length > 0", 4_000L, 150L) {
                                CookieManager.getInstance().flush()
                                readDomState(wv) { url, html ->
                                    finish(
                                        mapOf(
                                            "ok" to true,
                                            "finalUrl" to url,
                                            "html" to html,
                                            "cookieHeader" to (CookieManager.getInstance().getCookie(BASE_URL) ?: ""),
                                        ),
                                    )
                                }
                            }
                        }
                        "landing" -> {
                            // Wait briefly for LandingPage ShowLandingPage AJAX, then click #bntNavigate.
                            mainHandler.postDelayed({
                                val navJs = """
                                    (function() {
                                        var b = document.querySelector('#bntNavigate, input[name="bntNavigate"]');
                                        if (b) { b.click(); return 'clicked'; }
                                        return 'missing';
                                    })()
                                """.trimIndent()
                                evalDecoded(wv, navJs) {
                                    val homeDeadline = System.currentTimeMillis() + 20_000L
                                    fun waitHome() {
                                        evalDecoded(
                                            wv,
                                            "(window.location.href||'').toLowerCase().indexOf('studenthome.aspx')>=0 && document.querySelectorAll('a.a-uims-nav').length>0",
                                        ) { ready ->
                                            if (ready == true || System.currentTimeMillis() >= homeDeadline) {
                                                CookieManager.getInstance().flush()
                                                readDomState(wv) { url, html ->
                                                    finish(
                                                        mapOf(
                                                            "ok" to true,
                                                            "finalUrl" to url,
                                                            "html" to html,
                                                            "cookieHeader" to (CookieManager.getInstance().getCookie(BASE_URL) ?: ""),
                                                        ),
                                                    )
                                                }
                                            } else {
                                                mainHandler.postDelayed({ waitHome() }, 200L)
                                            }
                                        }
                                    }
                                    mainHandler.postDelayed({ waitHome() }, 350L)
                                }
                            }, 900L)
                        }
                        "badcap", "login_retry" -> {
                            extractCaptchaPngBase64(wv, 8_000L) { b64 ->
                                readDomState(wv) { url, html ->
                                    finish(
                                        mapOf(
                                            "ok" to false,
                                            "errorCode" to "captchaRejected",
                                            "message" to "Invalid CAPTCHA.",
                                            "captchaBase64" to b64,
                                            "finalUrl" to url,
                                            "html" to html,
                                        ),
                                    )
                                }
                            }
                        }
                        "badcred" -> {
                            readDomState(wv) { url, html ->
                                finish(
                                    mapOf(
                                        "ok" to false,
                                        "errorCode" to "invalidCredentials",
                                        "message" to "Invalid CUIMS UID or password.",
                                        "finalUrl" to url,
                                        "html" to html,
                                    ),
                                )
                            }
                        }
                        "error" -> {
                            readDomState(wv) { url, html ->
                                finish(
                                    mapOf(
                                        "ok" to false,
                                        "errorCode" to "portalDown",
                                        "message" to "CUIMS returned error.html during sign-in.",
                                        "finalUrl" to url,
                                        "html" to html,
                                    ),
                                )
                            }
                        }
                        else -> {
                            if (System.currentTimeMillis() >= deadline) {
                                readDomState(wv) { url, html ->
                                    finish(
                                        mapOf(
                                            "ok" to false,
                                            "errorCode" to "timeout",
                                            "message" to "Timed out waiting for CUIMS sign-in.",
                                            "finalUrl" to url,
                                            "html" to html,
                                        ),
                                    )
                                }
                            } else {
                                mainHandler.postDelayed({ checkOutcome() }, 200L)
                            }
                        }
                    }
                }
            }
            mainHandler.postDelayed({ checkOutcome() }, 500L)
        }
    }

    private fun handleFetchPage(
        path: String,
        waitForSelector: String?,
        extraWaitMs: Int,
        result: SafeResult,
        done: () -> Unit,
    ) {
        val url = resolvePinnedUrl(path)
        if (url == null) {
            result.success(
                mapOf(
                    "ok" to false,
                    "errorCode" to "insecureConnection",
                    "message" to "Blocked non-allowlisted URL.",
                ),
            )
            done()
            return
        }

        val replied = AtomicBoolean(false)
        fun finish(payload: Map<String, Any?>) {
            if (replied.compareAndSet(false, true)) {
                result.success(payload)
                done()
            }
        }

        val wv = ensureWebView()
        val headers = mapOf("Referer" to lastLoadedUrl.ifEmpty { "$BASE_URL/StudentHome.aspx" })
        loadAndWait(wv, url, 25_000L, headers = headers) { loaded, finishedUrl ->
            fun capture() {
                CookieManager.getInstance().flush()
                readDomState(wv) { finalUrl, html ->
                    finish(
                        mapOf(
                            "ok" to loaded,
                            "finalUrl" to finalUrl.ifEmpty { finishedUrl },
                            "html" to html,
                            "cookieHeader" to (CookieManager.getInstance().getCookie(BASE_URL) ?: ""),
                        ),
                    )
                }
            }

            fun waitExtra() {
                val safeExtra = extraWaitMs.coerceIn(0, 6_000).toLong()
                if (safeExtra > 0) {
                    mainHandler.postDelayed({ capture() }, safeExtra)
                } else {
                    capture()
                }
            }

            val sel = waitForSelector?.trim()
            if (!sel.isNullOrEmpty() && !finishedUrl.lowercase().contains("error.html") && !finishedUrl.lowercase().contains("login.aspx")) {
                val qSel = JSONObject.quote(sel)
                pollCondition(
                    wv,
                    "document.querySelectorAll($qSel).length > 0",
                    5_000L,
                    180L,
                ) { waitExtra() }
            } else {
                waitExtra()
            }
        }
    }

    private fun handlePostWebMethod(
        path: String,
        jsonBody: String,
        result: SafeResult,
        done: () -> Unit,
    ) {
        val url = resolvePinnedUrl(path)
        if (url == null) {
            result.success(
                mapOf(
                    "ok" to false,
                    "errorCode" to "insecureConnection",
                    "message" to "Blocked non-allowlisted WebMethod URL.",
                ),
            )
            done()
            return
        }

        val replied = AtomicBoolean(false)
        fun finish(payload: Map<String, Any?>) {
            if (replied.compareAndSet(false, true)) {
                result.success(payload)
                done()
            }
        }

        val wv = ensureWebView()
        val reqId = asyncCounter.getAndIncrement()
        val qUrl = JSONObject.quote(url)
        val qBody = JSONObject.quote(jsonBody)
        val startJs = """
            (function() {
                window.__cupulseAsync = window.__cupulseAsync || {};
                window.__cupulseAsync[$reqId] = { done: false };
                fetch($qUrl, {
                    method: 'POST',
                    credentials: 'include',
                    headers: {
                        'Content-Type': 'application/json; charset=UTF-8',
                        'X-Requested-With': 'XMLHttpRequest',
                        'Accept': 'application/json, text/javascript, */*; q=0.01'
                    },
                    body: $qBody
                }).then(function(r) {
                    return r.text().then(function(t) {
                        window.__cupulseAsync[$reqId] = { done: true, ok: true, statusCode: r.status, body: t, finalUrl: r.url || $qUrl };
                    });
                }).catch(function(e) {
                    window.__cupulseAsync[$reqId] = { done: true, ok: false, error: String(e) };
                });
                return true;
            })()
        """.trimIndent()

        evalDecoded(wv, startJs) {
            val pollJs = """
                (function() {
                    var s = window.__cupulseAsync && window.__cupulseAsync[$reqId];
                    if (s && s.done) {
                        delete window.__cupulseAsync[$reqId];
                        return JSON.stringify(s);
                    }
                    return '';
                })()
            """.trimIndent()
            pollCondition(wv, pollJs, 20_000L, 120L) { raw ->
                try {
                    val obj = JSONObject((raw as? String) ?: "{}")
                    if (!obj.optBoolean("done", false)) {
                        finish(mapOf("ok" to false, "errorCode" to "timeout", "message" to "WebMethod timed out."))
                    } else if (obj.optBoolean("ok", false)) {
                        finish(
                            mapOf(
                                "ok" to true,
                                "statusCode" to obj.optInt("statusCode", 200),
                                "body" to obj.optString("body", ""),
                                "finalUrl" to obj.optString("finalUrl", url),
                            ),
                        )
                    } else {
                        finish(
                            mapOf(
                                "ok" to false,
                                "errorCode" to "networkError",
                                "message" to obj.optString("error", "WebMethod failed."),
                            ),
                        )
                    }
                } catch (_: Throwable) {
                    finish(mapOf("ok" to false, "errorCode" to "networkError", "message" to "WebMethod parse error."))
                }
            }
        }
    }

    private fun handlePostForm(
        path: String,
        formBody: String,
        result: SafeResult,
        done: () -> Unit,
    ) {
        val url = resolvePinnedUrl(path)
        if (url == null) {
            result.success(
                mapOf(
                    "ok" to false,
                    "errorCode" to "insecureConnection",
                    "message" to "Blocked non-allowlisted form URL.",
                ),
            )
            done()
            return
        }

        val replied = AtomicBoolean(false)
        fun finish(payload: Map<String, Any?>) {
            if (replied.compareAndSet(false, true)) {
                result.success(payload)
                done()
            }
        }

        val wv = ensureWebView()
        val reqId = asyncCounter.getAndIncrement()
        val qUrl = JSONObject.quote(url)
        val qBody = JSONObject.quote(formBody)
        val startJs = """
            (function() {
                window.__cupulseAsync = window.__cupulseAsync || {};
                window.__cupulseAsync[$reqId] = { done: false };
                fetch($qUrl, {
                    method: 'POST',
                    credentials: 'include',
                    headers: {
                        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
                        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8'
                    },
                    body: $qBody
                }).then(function(r) {
                    return r.text().then(function(t) {
                        window.__cupulseAsync[$reqId] = { done: true, ok: true, statusCode: r.status, body: t, finalUrl: r.url || $qUrl };
                    });
                }).catch(function(e) {
                    window.__cupulseAsync[$reqId] = { done: true, ok: false, error: String(e) };
                });
                return true;
            })()
        """.trimIndent()

        evalDecoded(wv, startJs) {
            val pollJs = """
                (function() {
                    var s = window.__cupulseAsync && window.__cupulseAsync[$reqId];
                    if (s && s.done) {
                        delete window.__cupulseAsync[$reqId];
                        return JSON.stringify(s);
                    }
                    return '';
                })()
            """.trimIndent()
            pollCondition(wv, pollJs, 25_000L, 120L) { raw ->
                try {
                    val obj = JSONObject((raw as? String) ?: "{}")
                    if (!obj.optBoolean("done", false)) {
                        finish(mapOf("ok" to false, "errorCode" to "timeout", "message" to "Form postback timed out."))
                    } else if (obj.optBoolean("ok", false)) {
                        finish(
                            mapOf(
                                "ok" to true,
                                "statusCode" to obj.optInt("statusCode", 200),
                                "body" to obj.optString("body", ""),
                                "finalUrl" to obj.optString("finalUrl", url),
                            ),
                        )
                    } else {
                        finish(
                            mapOf(
                                "ok" to false,
                                "errorCode" to "networkError",
                                "message" to obj.optString("error", "Form postback failed."),
                            ),
                        )
                    }
                } catch (_: Throwable) {
                    finish(mapOf("ok" to false, "errorCode" to "networkError", "message" to "Form postback parse error."))
                }
            }
        }
    }

    private fun handleSelectDropdownAndWait(
        selectCss: String,
        optionValue: String,
        waitMs: Int,
        result: SafeResult,
        done: () -> Unit,
    ) {
        val replied = AtomicBoolean(false)
        fun finish(payload: Map<String, Any?>) {
            if (replied.compareAndSet(false, true)) {
                result.success(payload)
                done()
            }
        }

        val wv = ensureWebView()
        val qSel = JSONObject.quote(selectCss)
        val qVal = JSONObject.quote(optionValue)
        val triggerJs = """
            (function() {
                var sel = document.querySelector($qSel);
                if (!sel) return 'missing';
                sel.value = $qVal;
                var ev = new Event('change', { bubbles: true });
                sel.dispatchEvent(ev);
                if (typeof sel.onchange === 'function') {
                    try { sel.onchange(); } catch (e) {}
                }
                return 'changed';
            })()
        """.trimIndent()
        evalDecoded(wv, triggerJs) { status ->
            if (status != "changed") {
                finish(mapOf("ok" to false, "errorCode" to "parseError", "message" to "Dropdown not found."))
                return@evalDecoded
            }
            val safeWait = waitMs.coerceIn(500, 10_000).toLong()
            mainHandler.postDelayed({
                val idleJs = """
                    (function() {
                        try {
                            if (window.Sys && Sys.WebForms && Sys.WebForms.PageRequestManager) {
                                return !Sys.WebForms.PageRequestManager.getInstance().get_isInAsyncPostBack();
                            }
                        } catch (e) {}
                        return true;
                    })()
                """.trimIndent()
                pollCondition(wv, idleJs, 8_000L, 180L) {
                    readDomState(wv) { url, html ->
                        finish(
                            mapOf(
                                "ok" to true,
                                "finalUrl" to url,
                                "html" to html,
                            ),
                        )
                    }
                }
            }, safeWait)
        }
    }

    private fun handleFetchBinary(
        path: String,
        result: SafeResult,
        done: () -> Unit,
    ) {
        val url = resolvePinnedUrl(path)
        if (url == null) {
            result.success(
                mapOf(
                    "ok" to false,
                    "errorCode" to "insecureConnection",
                    "message" to "Blocked non-allowlisted binary URL.",
                ),
            )
            done()
            return
        }

        val replied = AtomicBoolean(false)
        fun finish(payload: Map<String, Any?>) {
            if (replied.compareAndSet(false, true)) {
                result.success(payload)
                done()
            }
        }

        val wv = ensureWebView()
        val reqId = asyncCounter.getAndIncrement()
        val qUrl = JSONObject.quote(url)
        val startJs = """
            (function() {
                window.__cupulseAsync = window.__cupulseAsync || {};
                window.__cupulseAsync[$reqId] = { done: false };
                fetch($qUrl, { credentials: 'include' }).then(function(r) {
                    var rUrl = (r.url || '').toLowerCase();
                    var ct = (r.headers.get('content-type') || '').toLowerCase();
                    if (rUrl.indexOf('login.aspx') >= 0) {
                        window.__cupulseAsync[$reqId] = { done: true, ok: false, errorCode: 'sessionExpired', statusCode: r.status, error: 'Session expired.' };
                        return;
                    }
                    if (rUrl.indexOf('error.html') >= 0 || r.status >= 400) {
                        window.__cupulseAsync[$reqId] = { done: true, ok: false, errorCode: 'portalDown', statusCode: r.status, error: 'CUIMS returned HTTP ' + r.status + '.' };
                        return;
                    }
                    return r.arrayBuffer().then(function(buf) {
                        var bytes = new Uint8Array(buf);
                        if (bytes.byteLength === 0) {
                            window.__cupulseAsync[$reqId] = { done: true, ok: false, errorCode: 'portalDown', statusCode: r.status, error: 'Empty binary response.' };
                            return;
                        }
                        if (ct.indexOf('text/html') >= 0 || ct.indexOf('text/plain') >= 0) {
                            var snippet = '';
                            for (var k = 0; k < Math.min(bytes.byteLength, 4096); k++) snippet += String.fromCharCode(bytes[k]);
                            var low = snippet.toLowerCase();
                            var isLogin = low.indexOf('txtuserid') >= 0 || low.indexOf('txtloginpassword') >= 0;
                            window.__cupulseAsync[$reqId] = {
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
                        window.__cupulseAsync[$reqId] = { done: true, ok: true, statusCode: r.status, base64: btoa(bin) };
                    });
                }).catch(function(e) {
                    window.__cupulseAsync[$reqId] = { done: true, ok: false, errorCode: 'networkError', error: String(e) };
                });
                return true;
            })()
        """.trimIndent()

        evalDecoded(wv, startJs) {
            val pollJs = """
                (function() {
                    var s = window.__cupulseAsync && window.__cupulseAsync[$reqId];
                    if (s && s.done) {
                        delete window.__cupulseAsync[$reqId];
                        return JSON.stringify(s);
                    }
                    return '';
                })()
            """.trimIndent()
            pollCondition(wv, pollJs, 15_000L, 120L) { raw ->
                try {
                    val obj = JSONObject((raw as? String) ?: "{}")
                    if (!obj.optBoolean("done", false)) {
                        finish(mapOf("ok" to false, "errorCode" to "timeout", "message" to "Binary fetch timed out."))
                    } else if (obj.optBoolean("ok", false)) {
                        finish(
                            mapOf(
                                "ok" to true,
                                "statusCode" to obj.optInt("statusCode", 200),
                                "base64" to obj.optString("base64", ""),
                            ),
                        )
                    } else {
                        finish(
                            mapOf(
                                "ok" to false,
                                "statusCode" to obj.optInt("statusCode", 0),
                                "errorCode" to obj.optString("errorCode", "networkError"),
                                "message" to obj.optString("error", "Binary fetch failed."),
                            ),
                        )
                    }
                } catch (_: Throwable) {
                    finish(mapOf("ok" to false, "errorCode" to "networkError", "message" to "Binary decode error."))
                }
            }
        }
    }

    private fun handleDownloadLecturePlanPdf(
        courseCode: String,
        eventTarget: String,
        eventArg: String,
        result: SafeResult,
        done: () -> Unit,
    ) {
        val replied = AtomicBoolean(false)
        fun finish(payload: Map<String, Any?>) {
            if (replied.compareAndSet(false, true)) {
                val errCode = payload["errorCode"] ?: "ok"
                val status = payload["statusCode"] ?: 0
                val ct = payload["contentType"] ?: ""
                val len = payload["byteLength"] ?: 0
                Log.d("CuimsWebView", "lpPdf: code=$errCode status=$status ct=$ct bytes=$len")
                result.success(payload)
                done()
            }
        }

        val wv = ensureWebView()
        val reqId = asyncCounter.getAndIncrement()
        val qCode = JSONObject.quote(courseCode.trim())
        val qTarget = JSONObject.quote(eventTarget.trim())
        val qArg = JSONObject.quote(eventArg.trim())
        val coursesUrl = "$BASE_URL/frmMyCourse.aspx"

        fun executePostbackFetch() {
            val startJs = """
                (function() {
                    window.__cupulseAsync = window.__cupulseAsync || {};
                    window.__cupulseAsync[$reqId] = { done: false };

                    function normCode(s) {
                        return String(s || '')
                            .trim()
                            .replace(/\s*\((?:T|P|L|PR|TH)\)\s*$/i, '')
                            .replace(/[-\s]+(?:T|P|L)$/i, '')
                            .replace(/[\s\-]+/g, '')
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
                            bytes[0] === 0x25 &&
                            bytes[1] === 0x50 &&
                            bytes[2] === 0x44 &&
                            bytes[3] === 0x46 &&
                            bytes[4] === 0x2D;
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
                            /window\.open\s*\(\s*['"]([^'"]+\.pdf(?:\?[^'"]*)?)['"]/i,
                            /location\.href\s*=\s*['"]([^'"]+\.pdf(?:\?[^'"]*)?)['"]/i,
                            /(?:href|src)\s*=\s*['"]([^'"]+\.pdf(?:\?[^'"]*)?)['"]/i
                        ];
                        for (var p = 0; p < patterns.length; p++) {
                            var m = htmlText.match(patterns[p]);
                            if (m && m[1]) {
                                try {
                                    var resolved = new URL(m[1], window.location.href);
                                    if (resolved.protocol === 'https:' && resolved.hostname.toLowerCase() === '$ALLOWED_HOST') {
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
                            window.__cupulseAsync[$reqId] = { done: true, ok: false, errorCode: 'SESSION_EXPIRED', message: 'Session expired.' };
                            return true;
                        }
                        if (curUrl.indexOf('error.html') >= 0) {
                            window.__cupulseAsync[$reqId] = { done: true, ok: false, errorCode: 'HTTP_ERROR', message: 'CUIMS returned error.html.' };
                            return true;
                        }

                        var target = $qTarget;
                        var arg = $qArg;
                        if (target && !hasTargetInDom(target)) {
                            target = '';
                            arg = '';
                        }

                        if (!target) {
                            var wantNorm = normCode($qCode);
                            var rows = document.querySelectorAll('#ContentPlaceHolder1_gvMyCourses tr, table tr');
                            for (var r = 1; r < rows.length; r++) {
                                var tds = rows[r].querySelectorAll('td');
                                if (tds.length < 2) continue;
                                var cellNorm = normCode(tds[0].innerText || tds[0].textContent || '');
                                var matchedRow = wantNorm && cellNorm === wantNorm;
                                if (!matchedRow && wantNorm) {
                                    for (var c = 1; c < Math.min(tds.length, 3); c++) {
                                        if (normCode(tds[c].innerText || tds[c].textContent || '') === wantNorm) {
                                            matchedRow = true;
                                            break;
                                        }
                                    }
                                }
                                if (!matchedRow) continue;

                                var links = rows[r].querySelectorAll('a, input, button');
                                for (var l = 0; l < links.length; l++) {
                                    var el = links[l];
                                    var rawAttr = (el.getAttribute('href') || '') + ' ' + (el.getAttribute('onclick') || '');
                                    var m = rawAttr.match(/__doPostBack\s*\(\s*'([^']+)'\s*,\s*'([^']*)'\s*\)/i);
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
                            window.__cupulseAsync[$reqId] = {
                                done: true,
                                ok: false,
                                errorCode: 'NO_PDF_UPLOADED',
                                message: 'No lecture plan PDF uploaded for this course yet.'
                            };
                            return true;
                        }

                        var form = document.forms[0] || document.querySelector('form');
                        if (!form) {
                            window.__cupulseAsync[$reqId] = {
                                done: true,
                                ok: false,
                                errorCode: 'HTTP_ERROR',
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
                                if (typ === 'submit' || typ === 'button' || typ === 'image' || typ === 'reset' || typ === 'file') {
                                    continue;
                                }
                                if ((typ === 'checkbox' || typ === 'radio') && !fld.checked) {
                                    continue;
                                }
                                params.append(fld.name, fld.value || '');
                            } else if (tag === 'select') {
                                if (fld.multiple) {
                                    for (var o = 0; o < fld.options.length; o++) {
                                        if (fld.options[o].selected) {
                                            params.append(fld.name, fld.options[o].value || '');
                                        }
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
                        if (actionUrl.indexOf('https://$ALLOWED_HOST/') !== 0) {
                            window.__cupulseAsync[$reqId] = {
                                done: true,
                                ok: false,
                                errorCode: 'insecureConnection',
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
                                window.__cupulseAsync[$reqId] = {
                                    done: true, ok: false, errorCode: 'SESSION_EXPIRED',
                                    statusCode: resp.status, contentType: ct, byteLength: 0,
                                    message: 'Session expired.'
                                };
                                return;
                            }
                            if (rUrl.indexOf('error.html') >= 0) {
                                window.__cupulseAsync[$reqId] = {
                                    done: true, ok: false, errorCode: 'HTTP_ERROR',
                                    statusCode: resp.status, contentType: ct, byteLength: 0,
                                    message: 'CUIMS returned error.html (HTTP ' + resp.status + ').'
                                };
                                return;
                            }
                            return resp.arrayBuffer().then(function(buf) {
                                var bytes = new Uint8Array(buf);
                                if (isPdfBytes(bytes)) {
                                    window.__cupulseAsync[$reqId] = {
                                        done: true, ok: true, statusCode: resp.status,
                                        contentType: ct, byteLength: bytes.byteLength,
                                        base64: bytesToBase64(bytes)
                                    };
                                    return;
                                }
                                if (resp.status >= 400) {
                                    window.__cupulseAsync[$reqId] = {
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
                                    for (var i = 0; i < snippetBytes.length; i++) {
                                        htmlText += String.fromCharCode(snippetBytes[i]);
                                    }
                                }
                                var lowHtml = htmlText.toLowerCase();
                                if (lowHtml.indexOf('txtuserid') >= 0 || lowHtml.indexOf('txtloginpassword') >= 0) {
                                    window.__cupulseAsync[$reqId] = {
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
                                                window.__cupulseAsync[$reqId] = {
                                                    done: true, ok: true, statusCode: pResp.status,
                                                    contentType: pct, byteLength: pBytes.byteLength,
                                                    base64: bytesToBase64(pBytes)
                                                };
                                            } else {
                                                window.__cupulseAsync[$reqId] = {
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
                                window.__cupulseAsync[$reqId] = {
                                    done: true, ok: false,
                                    errorCode: noPdfSignal ? 'NO_PDF_UPLOADED' : 'HTTP_ERROR',
                                    statusCode: resp.status, contentType: ct, byteLength: bytes.byteLength,
                                    message: noPdfSignal
                                        ? 'No lecture plan PDF uploaded for this course yet.'
                                        : 'CUIMS returned ' + (ct || 'HTML') + ' instead of PDF (HTTP ' + resp.status + ', ' + bytes.byteLength + ' B).'
                                };
                            });
                        }).catch(function(e) {
                            window.__cupulseAsync[$reqId] = {
                                done: true, ok: false, errorCode: 'HTTP_ERROR',
                                statusCode: 0, contentType: '', byteLength: 0,
                                message: 'PDF download failed.'
                            };
                        });
                    } catch (err) {
                        window.__cupulseAsync[$reqId] = {
                            done: true, ok: false, errorCode: 'HTTP_ERROR',
                            statusCode: 0, contentType: '', byteLength: 0,
                            message: 'PDF request error.'
                        };
                    }
                    return true;
                })()
            """.trimIndent()

            evalDecoded(wv, startJs) {
                val pollJs = """
                    (function() {
                        var s = window.__cupulseAsync && window.__cupulseAsync[$reqId];
                        if (s && s.done) {
                            delete window.__cupulseAsync[$reqId];
                            return JSON.stringify(s);
                        }
                        return '';
                    })()
                """.trimIndent()
                pollCondition(wv, pollJs, 22_000L, 150L) { raw ->
                    try {
                        val obj = JSONObject((raw as? String) ?: "{}")
                        if (!obj.optBoolean("done", false)) {
                            finish(mapOf("ok" to false, "errorCode" to "timeout", "message" to "Lecture plan download timed out."))
                        } else if (obj.optBoolean("ok", false)) {
                            finish(
                                mapOf(
                                    "ok" to true,
                                    "statusCode" to obj.optInt("statusCode", 200),
                                    "contentType" to obj.optString("contentType", "application/pdf"),
                                    "byteLength" to obj.optInt("byteLength", 0),
                                    "base64" to obj.optString("base64", ""),
                                ),
                            )
                        } else {
                            finish(
                                mapOf(
                                    "ok" to false,
                                    "errorCode" to obj.optString("errorCode", "HTTP_ERROR"),
                                    "statusCode" to obj.optInt("statusCode", 0),
                                    "contentType" to obj.optString("contentType", ""),
                                    "byteLength" to obj.optInt("byteLength", 0),
                                    "message" to obj.optString("message", "Could not download lecture plan PDF."),
                                ),
                            )
                        }
                    } catch (_: Throwable) {
                        finish(mapOf("ok" to false, "errorCode" to "HTTP_ERROR", "message" to "PDF response decode failed."))
                    }
                }
            }
        }

        val curUrl = (wv.url ?: "").lowercase()
        if (curUrl.contains("frmmycourse.aspx") && !curUrl.contains("error.html") && !curUrl.contains("login.aspx")) {
            pollCondition(
                wv,
                "!!document.querySelector('#ContentPlaceHolder1_gvMyCourses, a[id*=\"btnDownloadLP\"], input[name*=\"btnDownloadLP\"]')",
                6_000L,
                180L,
            ) {
                executePostbackFetch()
            }
        } else {
            val headers = mapOf("Referer" to "$BASE_URL/StudentHome.aspx")
            loadAndWait(wv, coursesUrl, 20_000L, headers = headers) { loaded, finishedUrl ->
                val low = finishedUrl.lowercase()
                if (!loaded) {
                    finish(mapOf("ok" to false, "errorCode" to "timeout", "message" to "Courses page did not load."))
                    return@loadAndWait
                }
                if (low.contains("login.aspx")) {
                    finish(mapOf("ok" to false, "errorCode" to "SESSION_EXPIRED", "message" to "Session expired."))
                    return@loadAndWait
                }
                if (low.contains("error.html")) {
                    finish(mapOf("ok" to false, "errorCode" to "HTTP_ERROR", "message" to "CUIMS returned error.html."))
                    return@loadAndWait
                }
                pollCondition(
                    wv,
                    "!!document.querySelector('#ContentPlaceHolder1_gvMyCourses, a[id*=\"btnDownloadLP\"], input[name*=\"btnDownloadLP\"]')",
                    8_000L,
                    180L,
                ) {
                    executePostbackFetch()
                }
            }
        }
    }

    private fun handleHydrateCookies(
        cookieHeader: String,
        result: SafeResult,
        done: () -> Unit,
    ) {
        val cm = CookieManager.getInstance()
        val pairs = cookieHeader.split(";").map { it.trim() }.filter { it.contains("=") }
        for (pair in pairs) {
            val eq = pair.indexOf('=')
            if (eq <= 0 || eq >= pair.length - 1) continue
            cm.setCookie(BASE_URL, "$pair; Path=/; Secure")
        }
        cm.flush()
        result.success(true)
        done()
    }

    fun destroy() {
        mainHandler.post {
            onNextPageFinished = null
            queue.clear()
            busy = false
            mainHandler.removeCallbacksAndMessages(null)
            webView?.let {
                it.stopLoading()
                it.destroy()
            }
            webView = null
        }
    }
}

package com.nxsaves.app

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.LinearLayout
import android.widget.TextView
import android.window.OnBackInvokedDispatcher
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import java.io.File

/**
 * Instagram's own login page in a WebView. Once the person is signed in (Instagram has set its
 * `sessionid` cookie), the Instagram cookies are written in Netscape format into the app's
 * cookies.txt, which the download engine reads, and the activity returns that file's path.
 */
class InstagramLoginActivity : Activity() {
    private val handler = Handler(Looper.getMainLooper())
    private lateinit var webView: WebView
    private var done = false

    private val checkSignedIn = object : Runnable {
        override fun run() {
            if (done) return
            val cookies = CookieManager.getInstance().getCookie(INSTAGRAM).orEmpty()
            if (sessionId(cookies) != null) complete(cookies) else handler.postDelayed(this, 1000)
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        webView = WebView(this).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            // Instagram shows a reduced page to the stock WebView user agent ("; wv").
            settings.userAgentString = settings.userAgentString.replace("; wv", "")
            webViewClient = WebViewClient()
            webChromeClient = WebChromeClient()
        }
        CookieManager.getInstance().apply {
            setAcceptCookie(true)
            setAcceptThirdPartyCookies(webView, true)
        }

        val title = TextView(this).apply {
            text = "Sign in to Instagram"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
        }
        val cancel = TextView(this).apply {
            text = "Cancel"
            setTextColor(LIME)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
            setTypeface(typeface, android.graphics.Typeface.BOLD)
            setPadding(dp(16), dp(10), dp(4), dp(10))
            setOnClickListener { cancel() }
        }
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(20), dp(8), dp(16), dp(8))
            addView(title, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(cancel)
        }
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(BACKGROUND)
            addView(bar, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))
            addView(webView, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
        }
        // Keep clear of the status bar, navigation bar and keyboard (apps are edge-to-edge now).
        ViewCompat.setOnApplyWindowInsetsListener(root) { view, insets ->
            val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime())
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            WindowInsetsCompat.CONSUMED
        }
        setContentView(root)

        if (Build.VERSION.SDK_INT >= 33) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT) { back() }
        }
        webView.loadUrl("$INSTAGRAM/accounts/login/")
        handler.postDelayed(checkSignedIn, 1500)
    }

    @Deprecated("Used before Android 13")
    override fun onBackPressed() = back()

    override fun onDestroy() {
        handler.removeCallbacks(checkSignedIn)
        webView.destroy()
        super.onDestroy()
    }

    private fun back() {
        if (webView.canGoBack()) webView.goBack() else cancel()
    }

    private fun cancel() {
        done = true
        setResult(RESULT_CANCELED)
        finish()
    }

    private fun complete(cookieHeader: String) {
        done = true
        CookieManager.getInstance().flush()
        val file = writeCookies(this, cookieHeader)
        setResult(RESULT_OK, Intent().putExtra(EXTRA_PATH, file.absolutePath))
        finish()
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    companion object {
        const val EXTRA_PATH = "path"
        private const val INSTAGRAM = "https://www.instagram.com"
        private const val HEADER = "# Netscape HTTP Cookie File"
        private val LIME = Color.rgb(212, 255, 58)
        private val BACKGROUND = Color.rgb(11, 11, 14)

        private fun sessionId(cookieHeader: String): String? = cookieHeader.split(';')
            .map { it.trim() }
            .firstOrNull { it.startsWith("sessionid=") }
            ?.substringAfter('=')
            ?.takeIf { it.isNotEmpty() }

        private fun cookiesFile(context: Context) = File(context.filesDir, "cookies.txt")

        /** Other sites' lines already in cookies.txt, without Instagram's. */
        private fun otherLines(file: File): List<String> =
            if (!file.exists()) emptyList()
            else file.readLines().filter { it.isNotBlank() && !it.startsWith("# Netscape") && !it.contains("instagram.com") }

        /** Writes the Instagram cookies (a `name=value; …` header) into cookies.txt, keeping other sites. */
        fun writeCookies(context: Context, cookieHeader: String): File {
            val file = cookiesFile(context)
            val expires = System.currentTimeMillis() / 1000 + 365L * 24 * 3600
            val instagram = cookieHeader.split(';').mapNotNull { part ->
                val name = part.substringBefore('=', "").trim()
                if (name.isEmpty()) null
                else ".instagram.com\tTRUE\t/\tTRUE\t$expires\t$name\t${part.substringAfter('=').trim()}"
            }
            file.writeText((listOf(HEADER) + otherLines(file) + instagram).joinToString("\n", postfix = "\n"))
            return file
        }

        /** Forgets the Instagram session. Returns cookies.txt's path if other sites' cookies remain in it. */
        fun signOut(context: Context): String? {
            CookieManager.getInstance().removeAllCookies(null)
            CookieManager.getInstance().flush()
            val file = cookiesFile(context)
            val others = otherLines(file)
            if (others.isEmpty()) {
                file.delete()
                return null
            }
            file.writeText((listOf(HEADER) + others).joinToString("\n", postfix = "\n"))
            return file.absolutePath
        }
    }
}

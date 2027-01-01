package io.github.kevin_the_llm.kevincalendar

import android.app.Activity
import android.content.Context
import android.os.Bundle
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintManager
import android.webkit.WebView
import android.webkit.WebViewClient

/** Draws a page of HTML off the screen, and opens Android's print window for it. */
class PagePrinter {
    /** Kept, because Android reads it while the print window is open. */
    private var page: WebView? = null

    /** Calls [whenOpen] once the print window is there. */
    fun print(activity: Activity, title: String, html: String, isWide: Boolean, whenOpen: () -> Unit) {
        // A new one runs no scripts, and the page has nothing to load.
        val newPage = WebView(activity)
        newPage.settings.blockNetworkLoads = true
        newPage.webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView, url: String) {
                openPrintWindow(activity, view, title, isWide)
                whenOpen()
            }
        }
        page = newPage
        newPage.loadDataWithBaseURL(null, html, "text/html", "utf-8", null)
    }

    private fun openPrintWindow(activity: Activity, page: WebView, title: String, isWide: Boolean) {
        val printManager = activity.getSystemService(Context.PRINT_SERVICE) as PrintManager
        var paper = PrintAttributes.MediaSize.UNKNOWN_PORTRAIT
        if (isWide) paper = PrintAttributes.MediaSize.UNKNOWN_LANDSCAPE
        val attributes = PrintAttributes.Builder().setMediaSize(paper).build()
        printManager.print(title, PageAdapter(page, title), attributes)
    }

    /** Gives the page to Android, and lets go of it when the print window closes.
     *  The page holds the screen, which would stay in memory with it. */
    private inner class PageAdapter(private val printedPage: WebView, title: String) : PrintDocumentAdapter() {
        private val pageAdapter = printedPage.createPrintDocumentAdapter(title)

        override fun onStart() = pageAdapter.onStart()

        override fun onLayout(
            oldAttributes: PrintAttributes?,
            newAttributes: PrintAttributes,
            cancellationSignal: CancellationSignal,
            callback: LayoutResultCallback,
            extras: Bundle?,
        ) = pageAdapter.onLayout(oldAttributes, newAttributes, cancellationSignal, callback, extras)

        override fun onWrite(
            pages: Array<out PageRange>,
            destination: ParcelFileDescriptor,
            cancellationSignal: CancellationSignal,
            callback: WriteResultCallback,
        ) = pageAdapter.onWrite(pages, destination, cancellationSignal, callback)

        override fun onFinish() {
            pageAdapter.onFinish()
            if (page === printedPage) page = null
            printedPage.destroy()
        }
    }
}

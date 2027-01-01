package io.github.kevin_the_llm.kevincalendar

import android.app.Activity
import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.os.Bundle
import android.util.TypedValue
import android.view.ViewGroup
import android.widget.LinearLayout

/**
 * Shows both widgets like a home screen does, for scripts/qa-phone.sh. A real
 * home screen only takes a widget from a person's finger. Not in the release.
 */
class WidgetTestActivity : Activity() {
    private lateinit var host: AppWidgetHost
    private lateinit var manager: AppWidgetManager

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        host = AppWidgetHost(this, HOST_ID)
        manager = AppWidgetManager.getInstance(this)
        // From an earlier start.
        host.deleteHost()
        val screen = LinearLayout(this)
        screen.orientation = LinearLayout.VERTICAL
        screen.fitsSystemWindows = true
        setContentView(screen)
        addWidget(screen, ComponentName(this, ScheduleWidget::class.java), heightDp = 300)
        addWidget(screen, ComponentName(this, MonthWidget::class.java), heightDp = 420)
    }

    override fun onStart() {
        super.onStart()
        host.startListening()
    }

    override fun onStop() {
        host.stopListening()
        super.onStop()
    }

    private fun addWidget(screen: ViewGroup, widget: ComponentName, heightDp: Int) {
        val widgetId = host.allocateAppWidgetId()
        // The script allows this with "appwidget grantbind".
        check(manager.bindAppWidgetIdIfAllowed(widgetId, widget, makeSize(heightDp))) { "Not allowed" }
        val view = host.createView(this, widgetId, manager.getAppWidgetInfo(widgetId))
        val metrics = resources.displayMetrics
        val height = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, heightDp.toFloat(), metrics)
        screen.addView(view, ViewGroup.LayoutParams.MATCH_PARENT, height.toInt())
    }

    private fun makeSize(heightDp: Int): Bundle {
        val size = Bundle()
        size.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, heightDp)
        size.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, heightDp)
        return size
    }

    companion object {
        private const val HOST_ID = 1
    }
}

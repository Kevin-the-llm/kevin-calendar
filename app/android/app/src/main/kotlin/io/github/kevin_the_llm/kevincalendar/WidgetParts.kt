package io.github.kevin_the_llm.kevincalendar

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.util.TypedValue
import android.widget.RemoteViews
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

// What both widgets are made of. The app's words are English on every phone.
private val FULL_DAY = DateTimeFormatter.ofPattern("EEEE d MMMM", Locale.ENGLISH)
private val MONTH_AND_YEAR = DateTimeFormatter.ofPattern("MMMM yyyy", Locale.ENGLISH)
private val SHORT_WEEKDAY = DateTimeFormatter.ofPattern("EEE", Locale.ENGLISH)

/** The colours of lib/ui/event_colours.dart. Android picks the light or dark one. */
private val EVENT_COLOURS = mapOf(
    "indigo" to R.color.event_indigo,
    "teal" to R.color.event_teal,
    "plum" to R.color.event_plum,
    "olive" to R.color.event_olive,
    "brown" to R.color.event_brown,
    "red" to R.color.event_red,
    "rust" to R.color.event_rust,
    "green" to R.color.event_green,
    "blue" to R.color.event_blue,
    "violet" to R.color.event_violet,
    "rose" to R.color.event_rose,
    "grey" to R.color.event_grey,
)

/** One that the person mixed. */
private val OWN_COLOUR = Regex("#[0-9A-F]{6}")

/** Like "Friday 25 December". */
fun fullDay(day: LocalDate): String = day.format(FULL_DAY)

/** Like "December 2026". */
fun monthAndYear(day: LocalDate): String = day.format(MONTH_AND_YEAR)

/** Like "FRI". */
fun shortWeekday(day: LocalDate): String = day.format(SHORT_WEEKDAY).uppercase(Locale.ENGLISH)

/**
 * Draws an event's colour behind [viewId], and the texts [textIds] readable on
 * it. [colour] is a name, or one that the person mixed, like #C2185B. An unknown
 * name is grey, as in the app.
 */
fun RemoteViews.drawColour(
    context: Context,
    viewId: Int,
    textIds: List<Int>,
    colour: String,
    cornerRadius: Float,
) {
    if (OWN_COLOUR.matches(colour)) {
        val fill = Color.parseColor(colour)
        setInt(viewId, "setBackgroundColor", fill)
        for (textId in textIds) setTextColor(textId, readableOn(fill))
    } else {
        setInt(viewId, "setBackgroundResource", EVENT_COLOURS[colour] ?: R.color.event_grey)
        for (textId in textIds) drawEventText(context, textId)
    }
    // Older phones draw square corners.
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        setViewOutlinePreferredRadius(viewId, cornerRadius, TypedValue.COMPLEX_UNIT_DIP)
    }
}

/** From Android 12 on, the text follows a switch to the dark theme by itself. */
private fun RemoteViews.drawEventText(context: Context, textId: Int) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        setColor(textId, "setTextColor", R.color.event_text)
    } else {
        setTextColor(textId, context.getColor(R.color.event_text))
    }
}

/** Black or white, whichever has more contrast on [fill]. */
private fun readableOn(fill: Int): Int {
    val luminance = Color.luminance(fill)
    val contrastOfWhite = 1.05f / (luminance + 0.05f)
    val contrastOfBlack = (luminance + 0.05f) / 0.05f
    return if (contrastOfWhite >= contrastOfBlack) Color.WHITE else Color.BLACK
}

/** Opens the app. */
fun makeAppIntent(context: Context): PendingIntent = makeScreenIntent(context, "open")

/** Opens the editor for a new event. */
fun makeCreateIntent(context: Context): PendingIntent =
    makeScreenIntent(context, MainActivity.CREATE_EVENT)

/** Opens [day] in the app. */
fun makeDayIntent(context: Context, day: LocalDate): PendingIntent =
    makeScreenIntent(context, "open $day", day)

private fun makeScreenIntent(context: Context, action: String, day: LocalDate? = null): PendingIntent {
    val intent = Intent(context, MainActivity::class.java)
        .setAction(action)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    if (day != null) intent.putExtra(MainActivity.EXTRA_DAY, "$day")
    val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    return PendingIntent.getActivity(context, 0, intent, flags)
}

/** What a widget shows before the person has signed in. */
fun drawSignedOut(context: Context): RemoteViews {
    val views = RemoteViews(context.packageName, R.layout.widget_signed_out)
    views.setOnClickPendingIntent(android.R.id.background, makeAppIntent(context))
    return views
}

package io.github.kevin_the_llm.kevincalendar

import android.content.Context
import io.github.kevin_the_llm.sharedlogin.LoginProvider

/** Lets the other Kevin apps on this phone use this app's login (lib/ui/app.dart). */
class CalendarLoginProvider : LoginProvider() {
    override fun startEngine(context: Context) {
        CalendarEngine.get(context)
    }
}

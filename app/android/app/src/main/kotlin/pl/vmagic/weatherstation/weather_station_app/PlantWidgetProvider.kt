package pl.vmagic.weatherstation.weather_station_app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Color
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider

class PlantWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            context,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val title = widgetData.getString("widget_title", "SWGT Plant") ?: "SWGT Plant"
        val status = widgetData.getString("widget_status", "OCZEKIWANIE") ?: "OCZEKIWANIE"
        val isOnline = widgetData.getBoolean("widget_online", false)
        val temp = widgetData.getString("widget_temp", "--.-°") ?: "--.-°"
        val humidity = widgetData.getString("widget_humidity", "Powietrze: --%") ?: "Powietrze: --%"
        val pressure = widgetData.getString("widget_pressure", "Ciśnienie: -- hPa") ?: "Ciśnienie: -- hPa"
        val soil = widgetData.getString("widget_soil", "Gleba: --") ?: "Gleba: --"
        val updated = widgetData.getString("widget_updated", "Otwórz aplikację") ?: "Otwórz aplikację"

        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.plant_widget).apply {
                setOnClickPendingIntent(R.id.widget_root, pendingIntent)
                setTextViewText(R.id.widget_title, title)
                setTextViewText(R.id.widget_status, status)
                setTextColor(
                    R.id.widget_status,
                    if (isOnline) Color.parseColor("#8FE2AF") else Color.parseColor("#FFCC80")
                )
                setTextViewText(R.id.widget_temp, temp)
                setTextViewText(R.id.widget_humidity, humidity)
                setTextViewText(R.id.widget_pressure, pressure)
                setTextViewText(R.id.widget_soil, soil)
                setTextViewText(R.id.widget_updated, updated)
            }
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}

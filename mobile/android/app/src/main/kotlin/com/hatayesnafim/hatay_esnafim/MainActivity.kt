package com.hatayesnafim.hatay_esnafim

import android.app.NotificationChannel
import android.app.NotificationManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createNotificationChannel()
    }

    /**
     * Yüksek öncelikli bildirim kanalı: bildirimler ekranın üstünde açılır pencere (heads-up) olarak,
     * sesli görünür. Kanal kimliği AndroidManifest (varsayılan kanal) ve push Edge Function ile aynı olmalı.
     * Android'de kanal bir kez oluşturulduktan sonra önemi kodla değiştirilemez (kullanıcı ayarlarından değişir).
     */
    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return

        val channel = NotificationChannel(CHANNEL_ID, "Kampanya ve duyurular", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Yeni kampanyalar, abonelik hatırlatmaları ve duyurular"
            enableVibration(true)
            enableLights(true)
            setSound(
                RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION),
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
        }
        manager.createNotificationChannel(channel)
    }

    companion object {
        const val CHANNEL_ID = "kampanyalar"
    }
}

package app.squared.squared

import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

/**
 * Receives pushes from Firebase. When the app is in the background Android
 * shows them itself (channel "activity"); when it is open, this shows the
 * banner and tells the app to reload, like the iPhone does.
 */
class SquareUpMessagingService : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        PushPlugin.onNewToken(token)
    }

    override fun onMessageReceived(message: RemoteMessage) {
        val data = message.data.toMap()
        val title = message.notification?.title ?: data["title"]
        val body = message.notification?.body ?: data["body"]
        if (title != null || body != null) {
            PushPlugin.show(this, title, body, data)
        }
        PushPlugin.onMessage(data)
    }
}

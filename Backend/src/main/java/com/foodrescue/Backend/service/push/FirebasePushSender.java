package com.foodrescue.Backend.service.push;

import com.foodrescue.Backend.event.NotificationEvent;
import com.google.firebase.messaging.AndroidConfig;
import com.google.firebase.messaging.AndroidNotification;
import com.google.firebase.messaging.ApnsConfig;
import com.google.firebase.messaging.Aps;
import com.google.firebase.messaging.BatchResponse;
import com.google.firebase.messaging.FirebaseMessaging;
import com.google.firebase.messaging.FirebaseMessagingException;
import com.google.firebase.messaging.MessagingErrorCode;
import com.google.firebase.messaging.MulticastMessage;
import com.google.firebase.messaging.Notification;
import com.google.firebase.messaging.SendResponse;
import lombok.extern.slf4j.Slf4j;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Sends push notifications through Firebase Cloud Messaging (HTTP v1).
 */
@Slf4j
public class FirebasePushSender implements PushSender {

    /** Must match the channel created by the Flutter app. */
    public static final String ANDROID_CHANNEL_ID = "food_rescue_default";

    private static final int MAX_TOKENS_PER_BATCH = 500;

    private final FirebaseMessaging messaging;

    public FirebasePushSender(FirebaseMessaging messaging) {
        this.messaging = messaging;
    }

    @Override
    public boolean isEnabled() {
        return true;
    }

    @Override
    public PushSendResult send(List<String> tokens, NotificationEvent event) {
        if (tokens == null || tokens.isEmpty()) {
            return PushSendResult.empty();
        }

        int successCount = 0;
        int failureCount = 0;
        List<String> invalidTokens = new ArrayList<>();
        Map<String, String> data = buildData(event);

        for (int start = 0; start < tokens.size(); start += MAX_TOKENS_PER_BATCH) {
            List<String> batch = tokens.subList(
                    start, Math.min(tokens.size(), start + MAX_TOKENS_PER_BATCH));

            MulticastMessage message = MulticastMessage.builder()
                    .addAllTokens(batch)
                    .setNotification(Notification.builder()
                            .setTitle(event.getTitle())
                            .setBody(event.getBody())
                            .build())
                    .putAllData(data)
                    .setAndroidConfig(AndroidConfig.builder()
                            .setPriority(AndroidConfig.Priority.HIGH)
                            .setNotification(AndroidNotification.builder()
                                    .setChannelId(ANDROID_CHANNEL_ID)
                                    .build())
                            .build())
                    .setApnsConfig(ApnsConfig.builder()
                            .setAps(Aps.builder()
                                    .setSound("default")
                                    .build())
                            .build())
                    .build();

            try {
                BatchResponse response = messaging.sendEachForMulticast(message);
                successCount += response.getSuccessCount();
                failureCount += response.getFailureCount();

                List<SendResponse> responses = response.getResponses();
                for (int i = 0; i < responses.size(); i++) {
                    SendResponse sendResponse = responses.get(i);
                    if (sendResponse.isSuccessful()) {
                        continue;
                    }

                    FirebaseMessagingException exception = sendResponse.getException();
                    MessagingErrorCode errorCode =
                            exception == null ? null : exception.getMessagingErrorCode();

                    if (errorCode == MessagingErrorCode.UNREGISTERED
                            || errorCode == MessagingErrorCode.INVALID_ARGUMENT
                            || errorCode == MessagingErrorCode.SENDER_ID_MISMATCH) {
                        invalidTokens.add(batch.get(i));
                    } else {
                        log.warn("FCM send failed (code {}): {}",
                                errorCode,
                                exception == null ? "unknown" : exception.getMessage());
                    }
                }
            } catch (FirebaseMessagingException e) {
                failureCount += batch.size();
                log.error("FCM batch send failed", e);
            } catch (RuntimeException e) {
                failureCount += batch.size();
                log.error("Unexpected FCM send failure", e);
            }
        }

        return new PushSendResult(successCount, failureCount, invalidTokens);
    }

    private static Map<String, String> buildData(NotificationEvent event) {
        Map<String, String> data = new HashMap<>();

        if (event.getDataPayload() != null) {
            event.getDataPayload().forEach((key, value) -> {
                if (key != null && value != null) {
                    data.put(key, value);
                }
            });
        }

        if (event.getEventType() != null) {
            data.put("eventType", event.getEventType().name());
        }
        if (event.getNotificationType() != null) {
            data.put("notificationType", event.getNotificationType().name());
        }
        if (event.getRelatedEntityId() != null) {
            data.put("relatedEntityId", event.getRelatedEntityId().toString());
        }

        return data;
    }
}

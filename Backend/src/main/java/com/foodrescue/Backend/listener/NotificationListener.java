package com.foodrescue.Backend.listener;

import com.foodrescue.Backend.event.NotificationEvent;
import com.foodrescue.Backend.service.PushNotificationService;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.scheduling.annotation.Async;
import org.springframework.stereotype.Component;
import org.springframework.transaction.event.TransactionPhase;
import org.springframework.transaction.event.TransactionalEventListener;

/**
 * Handles notification events after the creating transaction commits.
 *
 * Runs asynchronously so push delivery never blocks or fails the API request.
 * Push delivery goes through {@link PushNotificationService} (FCM HTTP v1).
 */
@Component
@RequiredArgsConstructor
@Slf4j
public class NotificationListener {

    private final PushNotificationService pushNotificationService;

    @Async
    @TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT, fallbackExecution = true)
    public void handleNotificationEvent(NotificationEvent event) {
        log.info("Received notification event: {} for user {}",
                event.getEventType(), event.getRecipientUserId());

        try {
            boolean delivered = pushNotificationService.sendPushNotification(event);
            log.info("Push notification delivery result: {}", delivered);
        } catch (Exception e) {
            // Swallow after logging: there is no broker retry queue any more, and a
            // failed push must not surface to the user who triggered the event.
            log.error("Failed to process notification event: {}", event.getEventType(), e);
        }
    }
}

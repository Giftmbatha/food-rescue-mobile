package com.foodrescue.Backend.service;

import com.foodrescue.Backend.entity.DeviceToken;
import com.foodrescue.Backend.event.NotificationEvent;
import com.foodrescue.Backend.repository.DeviceTokenRepository;
import com.foodrescue.Backend.service.push.PushSendResult;
import com.foodrescue.Backend.service.push.PushSender;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;

import java.util.List;

/**
 * Sends push notifications to every active device registered by the recipient.
 *
 * Tokens FCM reports as unregistered or malformed are deactivated so they are
 * never targeted again. Delivery failures are logged and reported through the
 * boolean return value; they never propagate to the caller.
 */
@Service
@RequiredArgsConstructor
@Slf4j
public class PushNotificationService {

    private final DeviceTokenRepository deviceTokenRepository;
    private final PushSender pushSender;

    /**
     * Send a push notification to all active devices of the recipient.
     *
     * @return true when the notification was delivered to every targeted device
     */
    public boolean sendPushNotification(NotificationEvent event) {
        if (!pushSender.isEnabled()) {
            log.debug("Push disabled; skipping event {}", event.getEventType());
            return false;
        }

        List<DeviceToken> devices =
                deviceTokenRepository.findByUserIdAndIsActiveTrue(event.getRecipientUserId());

        if (devices.isEmpty()) {
            log.info("No active devices for user {}; skipping push for {}",
                    event.getRecipientUserId(), event.getEventType());
            return false;
        }

        List<String> tokens = devices.stream()
                .map(DeviceToken::getToken)
                .toList();

        PushSendResult result = pushSender.send(tokens, event);

        for (String invalidToken : result.invalidTokens()) {
            deviceTokenRepository.findByToken(invalidToken).ifPresent(device -> {
                device.setIsActive(false);
                deviceTokenRepository.save(device);
            });
        }

        log.info("Push {} for user {}: {} delivered, {} failed, {} invalid token(s) deactivated",
                event.getEventType(),
                event.getRecipientUserId(),
                result.successCount(),
                result.failureCount(),
                result.invalidTokens().size());

        return result.failureCount() == 0 && result.successCount() > 0;
    }
}

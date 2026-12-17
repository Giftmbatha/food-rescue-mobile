package com.foodrescue.Backend.service.push;

import com.foodrescue.Backend.event.NotificationEvent;

import java.util.List;

/**
 * Transport for push notifications. Implemented by {@link FirebasePushSender}
 * when Firebase credentials are configured, otherwise by
 * {@link DisabledPushSender}.
 */
public interface PushSender {

    boolean isEnabled();

    /**
     * Send one notification to every token in the list. Must not throw:
     * delivery failures are reported in the result.
     */
    PushSendResult send(List<String> tokens, NotificationEvent event);
}

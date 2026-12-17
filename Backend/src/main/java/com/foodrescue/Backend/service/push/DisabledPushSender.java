package com.foodrescue.Backend.service.push;

import com.foodrescue.Backend.event.NotificationEvent;

import java.util.List;

/**
 * Used when Firebase credentials are not configured (local dev without push).
 */
public class DisabledPushSender implements PushSender {

    @Override
    public boolean isEnabled() {
        return false;
    }

    @Override
    public PushSendResult send(List<String> tokens, NotificationEvent event) {
        return PushSendResult.empty();
    }
}

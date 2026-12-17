package com.foodrescue.Backend.service.push;

import java.util.List;

/**
 * Outcome of one push send attempt.
 *
 * @param successCount  tokens FCM accepted
 * @param failureCount  tokens FCM rejected for any reason
 * @param invalidTokens tokens that should never be used again (unregistered
 *                      or malformed)
 */
public record PushSendResult(int successCount, int failureCount, List<String> invalidTokens) {

    public static PushSendResult empty() {
        return new PushSendResult(0, 0, List.of());
    }
}

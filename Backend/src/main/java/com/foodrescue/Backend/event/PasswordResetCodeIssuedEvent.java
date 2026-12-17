package com.foodrescue.Backend.event;

import java.util.UUID;

/**
 * Published inside the reset-request transaction and delivered to the email
 * listener only after that transaction commits.
 */
public record PasswordResetCodeIssuedEvent(
        UUID userId,
        String email,
        String recipientName,
        String code,
        int expiresInMinutes
) {
}

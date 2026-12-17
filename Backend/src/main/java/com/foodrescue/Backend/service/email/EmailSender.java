package com.foodrescue.Backend.service.email;

/**
 * Outbound transactional email.
 *
 * The implementation is chosen at startup from configuration: Resend when
 * app.email.resend.api-key is set, otherwise a console logger for local dev.
 */
public interface EmailSender {

    void sendPasswordResetCode(String toEmail, String recipientName, String code, int expiresInMinutes);
}

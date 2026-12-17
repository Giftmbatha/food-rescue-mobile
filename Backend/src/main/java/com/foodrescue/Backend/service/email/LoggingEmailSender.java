package com.foodrescue.Backend.service.email;

import lombok.extern.slf4j.Slf4j;

/**
 * Development fallback when RESEND_API_KEY is not configured.
 *
 * Prints the reset code to the backend console so the flow can be tested
 * end to end before the Resend domain is verified. Never select this in
 * production: anyone with log access could read live reset codes.
 */
@Slf4j
public class LoggingEmailSender implements EmailSender {

    @Override
    public void sendPasswordResetCode(String toEmail, String recipientName, String code, int expiresInMinutes) {
        log.info("""

                ========== PASSWORD RESET EMAIL (dev console) ==========
                To:      {}
                Name:    {}
                Code:    {}
                Expires: {} minutes
                ==========================================================
                """, toEmail, recipientName, code, expiresInMinutes);
    }
}

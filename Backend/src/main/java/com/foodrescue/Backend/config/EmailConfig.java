package com.foodrescue.Backend.config;

import com.foodrescue.Backend.service.email.EmailSender;
import com.foodrescue.Backend.service.email.LoggingEmailSender;
import com.foodrescue.Backend.service.email.ResendEmailSender;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Chooses the email transport based on configuration.
 *
 * RESEND_API_KEY set -> Resend HTTP API.
 * RESEND_API_KEY blank -> codes are logged to the console (local dev only).
 */
@Configuration
@Slf4j
public class EmailConfig {

    @Bean
    public EmailSender emailSender(
            @Value("${app.email.resend.api-key:}") String apiKey,
            @Value("${app.email.from:Food Rescue <onboarding@resend.dev>}") String fromAddress,
            @Value("${app.email.resend.base-url:https://api.resend.com}") String baseUrl) {

        if (apiKey == null || apiKey.isBlank()) {
            log.warn("RESEND_API_KEY is not set: password reset codes will be logged to the console. "
                    + "Do not run production like this.");
            return new LoggingEmailSender();
        }

        log.info("Email transport: Resend (from {})", fromAddress);
        return new ResendEmailSender(apiKey, fromAddress, baseUrl);
    }
}

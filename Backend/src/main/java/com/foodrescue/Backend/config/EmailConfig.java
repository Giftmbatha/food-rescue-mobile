package com.foodrescue.Backend.config;

import com.foodrescue.Backend.service.email.EmailSender;
import com.foodrescue.Backend.service.email.LoggingEmailSender;
import com.foodrescue.Backend.service.email.ResendEmailSender;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.env.Environment;

import java.util.Arrays;

/**
 * Chooses the email transport based on configuration.
 *
 * RESEND_API_KEY set -> Resend HTTP API.
 * RESEND_API_KEY blank -> codes are logged to the console (local dev only).
 * In the prod profile a blank key or sender is a startup error so reset codes
 * can never fall back to the logs in production.
 */
@Configuration
@Slf4j
public class EmailConfig {

    @Bean
    public EmailSender emailSender(
            @Value("${app.email.resend.api-key:}") String apiKey,
            @Value("${app.email.from:Food Rescue <onboarding@resend.dev>}") String fromAddress,
            @Value("${app.email.resend.base-url:https://api.resend.com}") String baseUrl,
            Environment environment) {

        boolean isProd = Arrays.stream(environment.getActiveProfiles())
                .anyMatch(profile -> profile.equalsIgnoreCase("prod"));

        if (apiKey == null || apiKey.isBlank()) {
            if (isProd) {
                throw new IllegalStateException(
                        "RESEND_API_KEY must be set in the prod profile; refusing to log password reset codes.");
            }
            log.warn("RESEND_API_KEY is not set: password reset codes will be logged to the console. "
                    + "Do not run production like this.");
            return new LoggingEmailSender();
        }

        if (isProd && (fromAddress == null || fromAddress.isBlank())) {
            throw new IllegalStateException("EMAIL_FROM must be set in the prod profile.");
        }

        log.info("Email transport: Resend (from {})", fromAddress);
        return new ResendEmailSender(apiKey, fromAddress, baseUrl);
    }
}

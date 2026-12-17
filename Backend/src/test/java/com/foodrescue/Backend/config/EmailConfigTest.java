package com.foodrescue.Backend.config;

import com.foodrescue.Backend.service.email.EmailSender;
import com.foodrescue.Backend.service.email.LoggingEmailSender;
import com.foodrescue.Backend.service.email.ResendEmailSender;
import org.junit.jupiter.api.Test;
import org.springframework.mock.env.MockEnvironment;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class EmailConfigTest {

    private final EmailConfig config = new EmailConfig();

    @Test
    void fallsBackToConsoleLoggingOutsideProdWhenKeyIsBlank() {
        EmailSender sender = config.emailSender(
                "", "Food Rescue <onboarding@resend.dev>", "https://api.resend.com",
                new MockEnvironment());

        assertThat(sender).isInstanceOf(LoggingEmailSender.class);
    }

    @Test
    void usesResendWhenKeyIsConfigured() {
        EmailSender sender = config.emailSender(
                "re_test_key", "Food Rescue <no-reply@example.org>", "https://api.resend.com",
                new MockEnvironment());

        assertThat(sender).isInstanceOf(ResendEmailSender.class);
    }

    @Test
    void refusesToLogResetCodesInProdWhenKeyIsBlank() {
        MockEnvironment env = new MockEnvironment();
        env.setActiveProfiles("prod");

        assertThatThrownBy(() -> config.emailSender(
                "", "Food Rescue <no-reply@example.org>", "https://api.resend.com", env))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("RESEND_API_KEY");
    }

    @Test
    void refusesBlankSenderInProd() {
        MockEnvironment env = new MockEnvironment();
        env.setActiveProfiles("prod");

        assertThatThrownBy(() -> config.emailSender(
                "re_test_key", " ", "https://api.resend.com", env))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("EMAIL_FROM");
    }
}

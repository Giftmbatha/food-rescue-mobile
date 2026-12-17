package com.foodrescue.Backend.listener;

import com.foodrescue.Backend.event.PasswordResetCodeIssuedEvent;
import com.foodrescue.Backend.service.email.EmailSender;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThatCode;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.verify;

@ExtendWith(MockitoExtension.class)
class PasswordResetEmailListenerTest {

    @Mock
    private EmailSender emailSender;

    @InjectMocks
    private PasswordResetEmailListener listener;

    @Test
    void deliversTheCodeThroughTheEmailSender() {
        PasswordResetCodeIssuedEvent event = event();

        listener.handlePasswordResetCodeIssued(event);

        verify(emailSender).sendPasswordResetCode(
                "donor@example.com", "Donor", "482913", 15);
    }

    @Test
    void swallowsEmailDeliveryFailures() {
        doThrow(new RuntimeException("Resend unavailable"))
                .when(emailSender).sendPasswordResetCode(anyString(), anyString(), anyString(), anyInt());

        assertThatCode(() -> listener.handlePasswordResetCodeIssued(event()))
                .doesNotThrowAnyException();
    }

    private PasswordResetCodeIssuedEvent event() {
        return new PasswordResetCodeIssuedEvent(
                UUID.randomUUID(), "donor@example.com", "Donor", "482913", 15);
    }
}

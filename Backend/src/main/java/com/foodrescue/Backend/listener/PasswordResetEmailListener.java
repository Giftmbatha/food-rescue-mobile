package com.foodrescue.Backend.listener;

import com.foodrescue.Backend.event.PasswordResetCodeIssuedEvent;
import com.foodrescue.Backend.service.email.EmailSender;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.scheduling.annotation.Async;
import org.springframework.stereotype.Component;
import org.springframework.transaction.event.TransactionPhase;
import org.springframework.transaction.event.TransactionalEventListener;

/**
 * Delivers password reset codes asynchronously after the request transaction
 * commits.
 *
 * Keeping the email off the request thread means the endpoint response time is
 * the same whether or not the email is registered, and a slow or failing email
 * provider never holds a database connection or fails the request.
 */
@Component
@RequiredArgsConstructor
@Slf4j
public class PasswordResetEmailListener {

    private final EmailSender emailSender;

    @Async
    @TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT, fallbackExecution = true)
    public void handlePasswordResetCodeIssued(PasswordResetCodeIssuedEvent event) {
        try {
            emailSender.sendPasswordResetCode(
                    event.email(),
                    event.recipientName(),
                    event.code(),
                    event.expiresInMinutes());
        } catch (RuntimeException e) {
            log.error("Failed to send password reset email for user {}", event.userId(), e);
        }
    }
}

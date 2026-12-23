package com.foodrescue.Backend.exception;

/**
 * An {@code Idempotency-Key} was reused for a different operation or payload.
 */
public class IdempotencyKeyReusedException extends RuntimeException {

    public IdempotencyKeyReusedException(String message) {
        super(message);
    }
}

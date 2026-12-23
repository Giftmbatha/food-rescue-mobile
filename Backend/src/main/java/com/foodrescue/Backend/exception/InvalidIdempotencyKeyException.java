package com.foodrescue.Backend.exception;

/**
 * The supplied {@code Idempotency-Key} header is too long or otherwise invalid.
 */
public class InvalidIdempotencyKeyException extends RuntimeException {

    public InvalidIdempotencyKeyException(String message) {
        super(message);
    }
}

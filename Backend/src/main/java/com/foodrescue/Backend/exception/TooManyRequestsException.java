package com.foodrescue.Backend.exception;

/**
 * Thrown when a client exceeds an authentication rate limit.
 *
 * Mapped to HTTP 429 so clients can back off and retry later.
 */
public class TooManyRequestsException extends RuntimeException {

    public TooManyRequestsException(String message) {
        super(message);
    }
}

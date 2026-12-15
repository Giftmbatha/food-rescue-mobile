package com.foodrescue.Backend.exception;

/**
 * Thrown when a token (refresh, verification, reset, etc.) is missing, expired,
 * malformed, or of the wrong type.
 *
 * Mapped to HTTP 401 so clients know to clear the session and re-authenticate,
 * instead of receiving 409 as they would from a generic IllegalArgumentException.
 */
public class InvalidTokenException extends RuntimeException {

    public InvalidTokenException(String message) {
        super(message);
    }
}

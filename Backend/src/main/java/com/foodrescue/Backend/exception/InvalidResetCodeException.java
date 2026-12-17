package com.foodrescue.Backend.exception;

/**
 * Thrown when a password reset code is missing, wrong, expired, already used,
 * or has exceeded its attempt limit.
 *
 * The message is deliberately identical for every case so it cannot be used
 * to probe whether an email is registered or a code exists.
 */
public class InvalidResetCodeException extends RuntimeException {

    public static final String MESSAGE = "That code is invalid or has expired";

    public InvalidResetCodeException() {
        super(MESSAGE);
    }
}

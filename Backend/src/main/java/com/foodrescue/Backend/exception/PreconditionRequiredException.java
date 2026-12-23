package com.foodrescue.Backend.exception;

/**
 * A write that requires optimistic concurrency control did not include the
 * expected version ({@code expectedUpdatedAt}). Answered with HTTP 428 so
 * clients can distinguish a missing precondition from a stale value.
 */
public class PreconditionRequiredException extends RuntimeException {

    public PreconditionRequiredException(String message) {
        super(message);
    }
}

package com.foodrescue.Backend.exception;

/**
 * A client tried to change an entity based on an old {@code updatedAt}.
 * Carries the current server state so the client can merge and retry.
 */
public class StaleWriteException extends RuntimeException {

    private final Object currentEntity;

    public StaleWriteException(String message, Object currentEntity) {
        super(message);
        this.currentEntity = currentEntity;
    }

    public Object getCurrentEntity() {
        return currentEntity;
    }
}

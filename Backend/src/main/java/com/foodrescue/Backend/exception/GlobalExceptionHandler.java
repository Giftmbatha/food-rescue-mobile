package com.foodrescue.Backend.exception;

import com.foodrescue.Backend.dto.ApiResponse;
import lombok.extern.slf4j.Slf4j;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.core.AuthenticationException;
import org.springframework.validation.FieldError;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.multipart.MaxUploadSizeExceededException;

import java.util.HashMap;
import java.util.Map;

/**
 * Global exception handler for all controllers.
 *
 * @RestControllerAdvice: Combines @ControllerAdvice and @ResponseBody.
 *   - @ControllerAdvice: Applies to all @Controller classes globally
 *   - @ResponseBody: Return values are serialized to JSON
 *
 * Centralizes error handling — no try-catch blocks in controllers.
 * Consistent error format across all endpoints.
 */
@RestControllerAdvice
@Slf4j
public class GlobalExceptionHandler {

    /**
     * Handle validation failures from @Valid annotation.
     *
     * Triggered when: @RequestBody DTO fails Bean Validation constraints
     * Example: Email blank, password too short, missing required field
     *
     * Extracts field-level errors and returns them in structured format.
     */
    @ExceptionHandler(MethodArgumentNotValidException.class)
    public ResponseEntity<ApiResponse<Void>> handleValidationErrors(
            MethodArgumentNotValidException ex) {

        Map<String, String> fieldErrors = new HashMap<>();

        // Extract field errors from the exception
        ex.getBindingResult().getAllErrors().forEach(error -> {
            String fieldName = ((FieldError) error).getField();
            String errorMessage = error.getDefaultMessage();
            fieldErrors.put(fieldName, errorMessage);
        });

        log.warn("Validation failed: {}", fieldErrors);

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("VALIDATION_ERROR")
                .description("Request validation failed")
                .fieldErrors(fieldErrors)
                .build();

        return ResponseEntity
                .status(HttpStatus.BAD_REQUEST)
                .body(ApiResponse.error(400, "Invalid request data", errorDetails));
    }

    /**
     * Handle malformed JSON or an unknown enum value in a request body.
     */
    @ExceptionHandler(HttpMessageNotReadableException.class)
    public ResponseEntity<ApiResponse<Void>> handleUnreadableBody(
            HttpMessageNotReadableException ex) {

        log.warn("Unreadable request body: {}", ex.getMostSpecificCause().getMessage());

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("INVALID_REQUEST")
                .description("Request body is missing or malformed")
                .build();

        return ResponseEntity
                .status(HttpStatus.BAD_REQUEST)
                .body(ApiResponse.error(400, "Request body is missing or malformed", errorDetails));
    }

    /**
     * Handle business logic violations.
     *
     * Triggered when: Service layer throws IllegalArgumentException
     * Example: Email already exists, invalid role, duplicate organization name
     */
    @ExceptionHandler(IllegalArgumentException.class)
    public ResponseEntity<ApiResponse<Void>> handleIllegalArgument(
            IllegalArgumentException ex) {

        log.warn("Business rule violation: {}", ex.getMessage());

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("BUSINESS_RULE_VIOLATION")
                .description(ex.getMessage())
                .build();

        return ResponseEntity
                .status(HttpStatus.CONFLICT)
                .body(ApiResponse.error(409, ex.getMessage(), errorDetails));
    }

    /**
     * Handle invalid, expired, or wrong-type tokens.
     *
     * Returns 401 so the client clears its session and sends the user back to
     * login. Without this, InvalidTokenException would fall through to the
     * catch-all handler and come back as 500.
     */
    @ExceptionHandler(InvalidTokenException.class)
    public ResponseEntity<ApiResponse<Void>> handleInvalidToken(
            InvalidTokenException ex) {

        log.warn("Invalid token: {}", ex.getMessage());

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("INVALID_TOKEN")
                .description(ex.getMessage())
                .build();

        return ResponseEntity
                .status(HttpStatus.UNAUTHORIZED)
                .body(ApiResponse.error(401, ex.getMessage(), errorDetails));
    }

    /**
     * Handle failed login attempts and other authentication failures.
     *
     * BadCredentialsException must not fall through to the catch-all handler:
     * a wrong password is a client error (401), not a server error (500).
     * The message is intentionally generic so it cannot be used to probe
     * which emails are registered.
     */
    @ExceptionHandler(AuthenticationException.class)
    public ResponseEntity<ApiResponse<Void>> handleAuthenticationFailure(
            AuthenticationException ex) {

        log.warn("Authentication failed: {}", ex.getClass().getSimpleName());

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("INVALID_CREDENTIALS")
                .description("Invalid email or password")
                .build();

        return ResponseEntity
                .status(HttpStatus.UNAUTHORIZED)
                .body(ApiResponse.error(401, "Invalid email or password", errorDetails));
    }

    /**
     * Handle @PreAuthorize denials raised inside controller methods.
     */
    @ExceptionHandler(AccessDeniedException.class)
    public ResponseEntity<ApiResponse<Void>> handleAccessDenied(AccessDeniedException ex) {
        log.warn("Access denied: {}", ex.getMessage());

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("ACCESS_DENIED")
                .description("You do not have permission to perform this action")
                .build();

        return ResponseEntity
                .status(HttpStatus.FORBIDDEN)
                .body(ApiResponse.error(403, "Access denied", errorDetails));
    }

    /**
     * Handle uploads larger than the configured multipart limits.
     */
    @ExceptionHandler(MaxUploadSizeExceededException.class)
    public ResponseEntity<ApiResponse<Void>> handleMaxUploadSize(
            MaxUploadSizeExceededException ex) {

        log.warn("Upload rejected: {}", ex.getMessage());

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("PAYLOAD_TOO_LARGE")
                .description("Uploaded file is too large")
                .build();

        return ResponseEntity
                .status(HttpStatus.PAYLOAD_TOO_LARGE)
                .body(ApiResponse.error(413, "Uploaded file is too large", errorDetails));
    }

    /**
     * Handle rate-limited auth requests.
     */
    @ExceptionHandler(TooManyRequestsException.class)
    public ResponseEntity<ApiResponse<Void>> handleTooManyRequests(
            TooManyRequestsException ex) {

        log.warn("Rate limit exceeded: {}", ex.getMessage());

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("RATE_LIMITED")
                .description(ex.getMessage())
                .build();

        return ResponseEntity
                .status(HttpStatus.TOO_MANY_REQUESTS)
                .body(ApiResponse.error(429, ex.getMessage(), errorDetails));
    }

    /**
     * Handle wrong, expired, used, or locked-out password reset codes.
     */
    @ExceptionHandler(InvalidResetCodeException.class)
    public ResponseEntity<ApiResponse<Void>> handleInvalidResetCode(
            InvalidResetCodeException ex) {

        log.warn("Password reset code rejected");

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("INVALID_RESET_CODE")
                .description(ex.getMessage())
                .build();

        return ResponseEntity
                .status(HttpStatus.BAD_REQUEST)
                .body(ApiResponse.error(400, ex.getMessage(), errorDetails));
    }

    /**
     * A conditional listing write used a stale {@code updatedAt}. Return 409
     * with the current entity in {@code data} so the client can refresh/merge.
     */
    @ExceptionHandler(StaleWriteException.class)
    public ResponseEntity<ApiResponse<Object>> handleStaleWrite(StaleWriteException ex) {
        log.warn("Stale write rejected: {}", ex.getMessage());

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("STALE_WRITE")
                .description(ex.getMessage())
                .build();

        ApiResponse<Object> body = ApiResponse.builder()
                .status(409)
                .statusText("error")
                .message(ex.getMessage())
                .data(ex.getCurrentEntity())
                .error(errorDetails)
                .build();

        return ResponseEntity.status(HttpStatus.CONFLICT).body(body);
    }

    /**
     * A concurrency-controlled write omitted {@code expectedUpdatedAt}.
     */
    @ExceptionHandler(PreconditionRequiredException.class)
    public ResponseEntity<ApiResponse<Void>> handlePreconditionRequired(
            PreconditionRequiredException ex) {

        log.warn("Missing write precondition: {}", ex.getMessage());

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("PRECONDITION_REQUIRED")
                .description(ex.getMessage())
                .build();

        return ResponseEntity
                .status(HttpStatus.PRECONDITION_REQUIRED)
                .body(ApiResponse.error(428, ex.getMessage(), errorDetails));
    }

    /**
     * An idempotency key was reused for a different operation or payload.
     */
    @ExceptionHandler(IdempotencyKeyReusedException.class)
    public ResponseEntity<ApiResponse<Void>> handleIdempotencyKeyReused(
            IdempotencyKeyReusedException ex) {

        log.warn("Idempotency key reused: {}", ex.getMessage());

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("IDEMPOTENCY_KEY_REUSED")
                .description(ex.getMessage())
                .build();

        return ResponseEntity
                .status(HttpStatus.CONFLICT)
                .body(ApiResponse.error(409, ex.getMessage(), errorDetails));
    }

    /**
     * Malformed idempotency key header (for example, too long).
     */
    @ExceptionHandler(InvalidIdempotencyKeyException.class)
    public ResponseEntity<ApiResponse<Void>> handleInvalidIdempotencyKey(
            InvalidIdempotencyKeyException ex) {

        log.warn("Invalid idempotency key: {}", ex.getMessage());

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("INVALID_IDEMPOTENCY_KEY")
                .description(ex.getMessage())
                .build();

        return ResponseEntity
                .status(HttpStatus.BAD_REQUEST)
                .body(ApiResponse.error(400, ex.getMessage(), errorDetails));
    }

    /**
     * Handle database constraint violations that slip past service checks.
     *
     * Example: two simultaneous rating requests for the same claim and rater.
     * The unique constraint wins the race; the client still gets a 409.
     */
    @ExceptionHandler(DataIntegrityViolationException.class)
    public ResponseEntity<ApiResponse<Void>> handleDataIntegrity(
            DataIntegrityViolationException ex) {

        log.warn("Data integrity violation: {}",
                ex.getMostSpecificCause().getMessage());

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("CONFLICT")
                .description("This action conflicts with existing data")
                .build();

        return ResponseEntity
                .status(HttpStatus.CONFLICT)
                .body(ApiResponse.error(409,
                        "This action conflicts with existing data", errorDetails));
    }

    /**
     * Handle unexpected server errors.
     *
     * Catch-all for exceptions not handled by specific handlers.
     * Logs full stack trace for debugging; returns generic message to client.
     *
     * Security principle: Never expose internal details (stack traces, SQL) to clients.
     */
    @ExceptionHandler(Exception.class)
    public ResponseEntity<ApiResponse<Void>> handleGenericException(Exception ex) {

        log.error("Unexpected error occurred", ex);

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("INTERNAL_ERROR")
                .description("An unexpected error occurred. Please try again later.")
                .build();

        return ResponseEntity
                .status(HttpStatus.INTERNAL_SERVER_ERROR)
                .body(ApiResponse.error(500, "Internal server error", errorDetails));
    }

    // Handle all unauthorized users

    @ExceptionHandler(IllegalStateException.class)
    public ResponseEntity<ApiResponse<Void>> handleIllegalState(IllegalStateException ex) {
        log.warn("Illegal state: {}", ex.getMessage());

        ApiResponse.ErrorDetails errorDetails = ApiResponse.ErrorDetails.builder()
                .code("ACCESS_DENIED")
                .description(ex.getMessage())
                .build();

        return ResponseEntity
                .status(HttpStatus.FORBIDDEN)
                .body(ApiResponse.error(403, ex.getMessage(), errorDetails));
    }
}
package com.foodrescue.Backend.controller;

import com.foodrescue.Backend.config.ImageConfig;
import com.foodrescue.Backend.dto.ImageUploadResponse;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.service.CurrentUserService;
import com.foodrescue.Backend.service.ListingImageService;
import com.foodrescue.Backend.service.storage.ImageObjectKeys;
import com.foodrescue.Backend.service.storage.ImageStorageService;
import com.foodrescue.Backend.service.storage.ImageStorageService.StoredImage;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.CacheControl;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.servlet.mvc.method.annotation.StreamingResponseBody;

import java.io.InputStream;
import java.time.Duration;

/**
 * REST endpoint for image uploads, reads, and deletes.
 *
 * Object keys are always scoped to their uploader:
 * {@code <folder>/<userId>/<uuid>.<ext>}. That makes ownership verifiable from
 * the key alone, including for uploads that have not been attached to a listing yet.
 */
@RestController
@RequestMapping("/api/v1/images")
@RequiredArgsConstructor
@Slf4j
public class ImageUploadController {

    private final ImageStorageService imageStorageService;
    private final ImageConfig imageConfig;
    private final CurrentUserService currentUserService;
    private final ListingImageService listingImageService;

    /**
     * Upload a single image.
     *
     * @param file the image file
     * @param folder optional folder prefix (e.g., "listings"); restricted to a single safe path segment
     * @return object key and pre-signed URL
     */
    @PostMapping("/upload")
    public ResponseEntity<ImageUploadResponse> uploadImage(
            @RequestParam("file") MultipartFile file,
            @RequestParam(value = "folder", required = false, defaultValue = "") String folder) {

        validateFile(file);

        User currentUser = currentUserService.getCurrentUser();

        // Force every upload under the caller's own namespace, regardless of what
        // the client sends. Ownership checks on delete rely on this layout.
        String folderPrefix = ImageObjectKeys.folderPrefix(
                sanitizeFolder(folder), currentUser.getId());

        String objectKey = imageStorageService.uploadImage(file, folderPrefix);
        String presignedUrl = imageStorageService.generatePresignedUrl(objectKey, 15);

        log.info("Image uploaded: {} by user {}", objectKey, currentUser.getId());

        return ResponseEntity.ok(ImageUploadResponse.builder()
                .objectKey(objectKey)
                .presignedUrl(presignedUrl)
                .expiresInMinutes(15)
                .build());
    }

    /**
     * Serve an image by its storage object key.
     *
     * This endpoint is public (see SecurityConfig) so Flutter's
     * Image.network widget can load images without custom headers.
     * Object keys are UUID-based and not enumerable.
     */
    @GetMapping("/view/{*objectKey}")
    public ResponseEntity<StreamingResponseBody> viewImage(@PathVariable String objectKey) {
        String key = stripLeadingSlash(objectKey);

        StoredImage image;
        try {
            image = imageStorageService.loadImage(key);
        } catch (RuntimeException ex) {
            // Unknown or deleted object: the client only needs to know it is missing.
            log.warn("Unable to load image '{}': {}", key, ex.getMessage());
            return ResponseEntity.notFound().build();
        }

        StreamingResponseBody body = outputStream -> {
            try (InputStream inputStream = image.stream()) {
                inputStream.transferTo(outputStream);
            }
        };

        return ResponseEntity.ok()
                .contentType(MediaType.parseMediaType(image.contentType()))
                .cacheControl(CacheControl.maxAge(Duration.ofDays(365)).cachePublic().immutable())
                .body(body);
    }

    /**
     * Generate fresh pre-signed URL for an existing image.
     * Called when mobile app needs to refresh expired URLs.
     */
    @GetMapping("/url")
    public ResponseEntity<ImageUploadResponse> getPresignedUrl(
            @RequestParam String objectKey,
            @RequestParam(defaultValue = "15") int expiryMinutes) {

        String url = imageStorageService.generatePresignedUrl(objectKey, expiryMinutes);

        return ResponseEntity.ok(ImageUploadResponse.builder()
                .objectKey(objectKey)
                .presignedUrl(url)
                .expiresInMinutes(expiryMinutes)
                .build());
    }

    /**
     * Delete an image by object key.
     *
     * Only the user who uploaded the image may delete it. Ownership is checked
     * from the user-id segment of the key; anyone else gets 403.
     */
    @DeleteMapping("/{*objectKey}")
    public ResponseEntity<Void> deleteImage(@PathVariable String objectKey) {
        String key = stripLeadingSlash(objectKey);
        User currentUser = currentUserService.getCurrentUser();

        if (!ImageObjectKeys.isOwnedBy(key, currentUser.getId())) {
            log.warn("User {} attempted to delete image '{}' they do not own",
                    currentUser.getId(), key);
            throw new AccessDeniedException("You can only delete your own images");
        }

        listingImageService.removeImageRecords(key);
        imageStorageService.deleteImage(key);

        log.info("Image deleted: {} by user {}", key, currentUser.getId());
        return ResponseEntity.noContent().build();
    }

    // --- Validation and ownership ---

    private void validateFile(MultipartFile file) {
        if (file.isEmpty()) {
            throw new IllegalArgumentException("File is empty");
        }

        long maxSizeBytes = (long) imageConfig.getMaxSizeMb() * 1024 * 1024;
        if (file.getSize() > maxSizeBytes) {
            throw new IllegalArgumentException(
                    "File too large. Max size: " + imageConfig.getMaxSizeMb() + "MB");
        }

        String contentType = file.getContentType();
        if (contentType == null || !imageConfig.getAllowedTypes().contains(contentType)) {
            throw new IllegalArgumentException(
                    "Invalid file type. Allowed: " + imageConfig.getAllowedTypes());
        }
    }

    /**
     * Keep only a single safe path segment. Unknown input falls back to "listings".
     */
    private String sanitizeFolder(String folder) {
        if (folder == null) {
            return "listings";
        }
        String cleaned = folder.replaceAll("[^a-zA-Z0-9_-]", "");
        return cleaned.isEmpty() ? "listings" : cleaned;
    }

    private String stripLeadingSlash(String key) {
        return key.startsWith("/") ? key.substring(1) : key;
    }
}

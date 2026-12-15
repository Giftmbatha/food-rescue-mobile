package com.foodrescue.Backend.service.storage;

import java.util.UUID;

/**
 * Ownership rules for stored image object keys.
 *
 * Every upload is stored under {@code <folder>/<uploaderId>/<filename>}, so the
 * owning user can be verified from the key alone. This applies to unattached
 * uploads as well as images already attached to a listing.
 */
public final class ImageObjectKeys {

    private ImageObjectKeys() {
    }

    /**
     * Namespace prefix that a user's uploads are stored under.
     */
    public static String folderPrefix(String folder, UUID ownerId) {
        return folder + "/" + ownerId + "/";
    }

    /**
     * True when the key is shaped {@code <folder>/<userId>/<filename>}, belongs
     * to {@code ownerId}, and contains no empty or traversal segments.
     */
    public static boolean isOwnedBy(String objectKey, UUID ownerId) {
        if (objectKey == null || ownerId == null) {
            return false;
        }

        String[] parts = objectKey.split("/", -1);
        if (parts.length < 3) {
            return false;
        }

        for (String part : parts) {
            if (part.isEmpty() || ".".equals(part) || "..".equals(part)) {
                return false;
            }
        }

        return parts[1].equals(ownerId.toString());
    }
}

package com.foodrescue.Backend.service.storage;

import org.junit.jupiter.api.Test;

import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;

class ImageObjectKeysTest {

    private final UUID owner = UUID.randomUUID();
    private final UUID other = UUID.randomUUID();

    @Test
    void acceptsKeyUnderOwnersFolder() {
        String key = ImageObjectKeys.folderPrefix("listings", owner) + "photo.jpg";

        assertThat(ImageObjectKeys.isOwnedBy(key, owner)).isTrue();
        assertThat(ImageObjectKeys.isOwnedBy(key, other)).isFalse();
    }

    @Test
    void rejectsLegacyFlatKeys() {
        assertThat(ImageObjectKeys.isOwnedBy("listings/abc.jpg", owner)).isFalse();
        assertThat(ImageObjectKeys.isOwnedBy("abc.jpg", owner)).isFalse();
    }

    @Test
    void rejectsTraversalAndMalformedKeys() {
        assertThat(ImageObjectKeys.isOwnedBy(
                "listings/" + owner + "/../" + other + "/abc.jpg", owner)).isFalse();
        assertThat(ImageObjectKeys.isOwnedBy(
                "listings/" + owner + "//abc.jpg", owner)).isFalse();
        assertThat(ImageObjectKeys.isOwnedBy(null, owner)).isFalse();
    }
}

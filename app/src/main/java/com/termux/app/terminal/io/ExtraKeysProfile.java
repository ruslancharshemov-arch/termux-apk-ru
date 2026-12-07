package com.termux.app.terminal.io;

import androidx.annotation.NonNull;

import com.termux.shared.termux.extrakeys.ExtraKeysConstants;
import com.termux.shared.termux.extrakeys.ExtraKeysInfo;

import org.json.JSONException;
import org.json.JSONObject;

/**
 * Versioned, portable representation of a Termux extra-keys layout.
 *
 * This class deliberately stores only the extra-keys matrix and its display style.
 * It does not execute shell commands or modify the active properties file.
 */
public final class ExtraKeysProfile {

    public static final int CURRENT_SCHEMA_VERSION = 1;
    private static final int MAX_PROFILE_NAME_LENGTH = 48;
    private static final int MAX_KEYS_JSON_LENGTH = 16 * 1024;

    private final String name;
    private final String style;
    private final String keysJson;

    private ExtraKeysProfile(@NonNull String name, @NonNull String style,
                             @NonNull String keysJson) {
        this.name = name;
        this.style = style;
        this.keysJson = keysJson;
    }

    /**
     * Create and validate a profile from a JSON matrix accepted by ExtraKeysInfo.
     */
    @NonNull
    public static ExtraKeysProfile create(@NonNull String name, @NonNull String style,
                                          @NonNull String keysJson) throws JSONException {
        String cleanName = name.trim();
        if (cleanName.isEmpty() || cleanName.length() > MAX_PROFILE_NAME_LENGTH) {
            throw new JSONException("Название раскладки должно содержать от 1 до "
                + MAX_PROFILE_NAME_LENGTH + " символов");
        }
        if (!("default".equals(style) || "arrows-only".equals(style)
            || "arrows-all".equals(style) || "all".equals(style) || "none".equals(style))) {
            throw new JSONException("Неизвестный стиль отображения клавиш: " + style);
        }
        if (keysJson.length() == 0 || keysJson.length() > MAX_KEYS_JSON_LENGTH) {
            throw new JSONException("Размер схемы клавиш недопустим");
        }

        // Reuse the upstream parser so imported layouts follow Termux's real syntax.
        new ExtraKeysInfo(keysJson, style, ExtraKeysConstants.CONTROL_CHARS_ALIASES);
        return new ExtraKeysProfile(cleanName, style, keysJson);
    }

    @NonNull
    public static ExtraKeysProfile fromJson(@NonNull String json) throws JSONException {
        JSONObject root = new JSONObject(json);
        int version = root.optInt("schemaVersion", -1);
        if (version != CURRENT_SCHEMA_VERSION) {
            throw new JSONException("Неподдерживаемая версия профиля: " + version);
        }
        if (!"termux-extra-keys-profile".equals(root.optString("format"))) {
            throw new JSONException("Это не файл профиля дополнительных клавиш Termux");
        }
        return create(root.getString("name"), root.getString("style"),
            root.getString("keys"));
    }

    @NonNull
    public String toJson() throws JSONException {
        JSONObject root = new JSONObject();
        root.put("format", "termux-extra-keys-profile");
        root.put("schemaVersion", CURRENT_SCHEMA_VERSION);
        root.put("name", name);
        root.put("style", style);
        root.put("keys", keysJson);
        return root.toString(2);
    }

    @NonNull
    public String getName() {
        return name;
    }

    @NonNull
    public String getStyle() {
        return style;
    }

    @NonNull
    public String getKeysJson() {
        return keysJson;
    }
}

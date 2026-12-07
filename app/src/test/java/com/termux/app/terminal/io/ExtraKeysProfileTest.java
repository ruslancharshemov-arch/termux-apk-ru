package com.termux.app.terminal.io;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.fail;

import org.json.JSONException;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;

@RunWith(RobolectricTestRunner.class)
public class ExtraKeysProfileTest {

    @Test
    public void profileRoundTripsWithoutChangingLayout() throws Exception {
        String matrix = "[[\"ESC\",\"TAB\",\"CTRL\",\"ALT\"],[\"LEFT\",\"DOWN\",\"UP\",\"RIGHT\"]]";
        ExtraKeysProfile original = ExtraKeysProfile.create("Программирование", "default", matrix);

        ExtraKeysProfile restored = ExtraKeysProfile.fromJson(original.toJson());

        assertEquals("Программирование", restored.getName());
        assertEquals("default", restored.getStyle());
        assertEquals(matrix, restored.getKeysJson());
    }

    @Test
    public void rejectsUnsupportedSchemaVersion() throws Exception {
        try {
            ExtraKeysProfile.fromJson("{\"format\":\"termux-extra-keys-profile\","
                + "\"schemaVersion\":99,\"name\":\"X\",\"style\":\"default\","
                + "\"keys\":\"[[\\\"ESC\\\"]]\\"}");
            fail("Unsupported schema version must be rejected");
        } catch (JSONException expected) {
            // Expected: profiles from a future incompatible schema must not be applied.
        }
    }

    @Test
    public void rejectsInvalidExtraKeysMatrix() throws Exception {
        try {
            ExtraKeysProfile.create("Bad", "default", "{not-json}");
            fail("Malformed matrix must be rejected");
        } catch (JSONException expected) {
            // Expected: validate with Termux's own extra-keys parser.
        }
    }
}

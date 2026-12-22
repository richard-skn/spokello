package app.whisperless.android;

import android.util.JsonReader;
import android.util.JsonToken;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.util.HashMap;
import java.util.Map;

/** Untrusted release listings only identify asset IDs. Authenticate the exact manifest before parsing. */
final class UpdateCatalog {
    String tag = "";
    private boolean draft = true;
    private boolean prerelease = true;
    private final Map<String, Long> ids = new HashMap<>(), sizes = new HashMap<>();

    static final class Incomplete extends IOException {
        private static final long serialVersionUID = 1L;
    }

    private static JsonReader reader(byte[] bytes) {
        return new JsonReader(new InputStreamReader(new ByteArrayInputStream(bytes),
                StandardCharsets.UTF_8.newDecoder()));
    }

    private static long number(JsonReader json) throws IOException {
        if (json.peek() != JsonToken.NUMBER) throw new IOException();
        String raw = json.nextString();
        if (!raw.matches("[0-9]{1,18}")) throw new IOException();
        return Long.parseLong(raw);
    }

    private static String text(JsonReader json) throws IOException {
        if (json.peek() != JsonToken.STRING) throw new IOException();
        return json.nextString();
    }

    private void asset(JsonReader json) throws IOException {
        String name = "";
        long id = 0, size = 0;
        json.beginObject();
        while (json.hasNext()) {
            switch (json.nextName()) {
                case "id": id = number(json); break;
                case "name": name = text(json); break;
                case "size": size = number(json); break;
                default: json.skipValue();
            }
        }
        json.endObject();
        if (id <= 0 || name.isEmpty() || ids.put(name, id) != null) throw new IOException();
        sizes.put(name, size);
    }

    private void read(JsonReader json) throws IOException {
        json.beginObject();
        while (json.hasNext()) {
            switch (json.nextName()) {
                case "tag_name": tag = text(json); break;
                case "draft": draft = json.nextBoolean(); break;
                case "prerelease": prerelease = json.nextBoolean(); break;
                case "assets":
                    json.beginArray();
                    while (json.hasNext()) asset(json);
                    json.endArray();
                    break;
                default: json.skipValue();
            }
        }
        json.endObject();
    }

    private boolean hasAsset(String name, long limit) {
        long size = sizes.getOrDefault(name, 0L);
        return size > 0 && size <= limit;
    }

    static UpdateCatalog newest(byte[] input, String installed) throws IOException {
        boolean stable = !installed.contains("-");
        UpdateCatalog newest = null;
        boolean incomplete = false;
        try (JsonReader json = reader(input)) {
            json.beginArray();
            while (json.hasNext()) {
                UpdateCatalog entry = new UpdateCatalog();
                entry.read(json);
                if (entry.draft || !entry.tag.startsWith("v")) continue;
                String version = entry.tag.substring(1);
                if (stable && (entry.prerelease || version.contains("-"))) continue;
                if (!UpdateRelease.newer(version, installed)) continue;
                // A desktop-only release has no Android asset. An APK still requires a signed manifest.
                if (!entry.ids.containsKey(entry.apk())) continue;
                if (!entry.hasAsset(entry.apk(), UpdateRelease.MAX_APK)
                        || !entry.hasAsset(UpdateRelease.MANIFEST, UpdateRelease.MAX_MANIFEST)
                        || !entry.hasAsset(UpdateRelease.SIGNATURE, UpdateRelease.MAX_SIGNATURE)) {
                    incomplete = true;
                    continue;
                }
                newest = entry;
                installed = version;
            }
            json.endArray();
            if (json.peek() != JsonToken.END_DOCUMENT) throw new IOException();
        }
        if (newest == null && incomplete) throw new Incomplete();
        return newest;
    }

    private String apk() { return "Spokello-" + tag.substring(1) + ".apk"; }

    long apkId(long signedSize) throws GeneralSecurityException {
        if (sizes.get(apk()) != signedSize) throw new GeneralSecurityException();
        return ids.get(apk());
    }

    byte[] manifest(UpdateHttp http) throws IOException {
        return http.asset(ids.get(UpdateRelease.MANIFEST), UpdateRelease.MAX_MANIFEST);
    }

    byte[] signature(UpdateHttp http) throws IOException {
        return http.asset(ids.get(UpdateRelease.SIGNATURE), UpdateRelease.MAX_SIGNATURE);
    }

    static UpdateRelease verified(String tag, byte[] bytes, byte[] signature, long now)
            throws IOException, GeneralSecurityException {
        UpdateRelease.authenticate(bytes, signature, Publisher.PUBLIC_KEY);
        if (!Publisher.VERSION.contains("-") && tag.contains("-")) throw new GeneralSecurityException();
        return parse(tag, bytes, now);
    }

    static UpdateRelease parse(String tag, byte[] bytes, long now) throws IOException, GeneralSecurityException {
        String version = "", file = "", hash = "";
        long schema = -1, build = -1, expires = -1, size = -1;
        try (JsonReader json = reader(bytes)) {
            json.beginObject();
            while (json.hasNext()) {
                switch (json.nextName()) {
                    case "schema": schema = number(json); break;
                    case "version": version = text(json); break;
                    case "build": build = number(json); break;
                    case "expires": expires = number(json); break;
                    case "assets":
                        json.beginObject();
                        while (json.hasNext()) {
                            if (!"android".equals(json.nextName())) {
                                json.skipValue();
                                continue;
                            }
                            json.beginObject();
                            while (json.hasNext()) {
                                switch (json.nextName()) {
                                    case "name": file = text(json); break;
                                    case "size": size = number(json); break;
                                    case "sha256": hash = text(json); break;
                                    default: json.skipValue();
                                }
                            }
                            json.endObject();
                        }
                        json.endObject();
                        break;
                    default: json.skipValue();
                }
            }
            json.endObject();
            if (json.peek() != JsonToken.END_DOCUMENT) throw new IOException();
        }
        return new UpdateRelease(tag, schema, version, build, expires, file, size, hash, now);
    }
}

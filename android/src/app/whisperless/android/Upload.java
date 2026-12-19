package app.whisperless.android;

import java.io.BufferedOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.UUID;
import javax.net.ssl.HttpsURLConnection;

/** One explicit upload. The caller owns the clip and destroys it when this request finishes. */
final class Upload {
    private static final int MAX_RESPONSE = 1024 * 1024;
    private volatile boolean cancelled;
    private volatile HttpsURLConnection active;

    void cancel() {
        cancelled = true;
        HttpsURLConnection request = active;
        if (request != null) new Thread(request::disconnect, "Abbruch").start();
    }

    private void check() throws IOException {
        if (cancelled) throw new IOException();
    }

    String send(Provider provider, String model, String key, VoiceClip clip) throws IOException {
        if (!provider.models.contains(model) || !provider.accepts(key) || clip.problem() != null) {
            throw new IllegalArgumentException();
        }
        check();
        String boundary = "Whisperless-" + UUID.randomUUID();
        boolean scribe = provider == Provider.ELEVENLABS;
        boolean raw = provider == Provider.DEEPGRAM;
        byte[] head = new byte[0], tail = new byte[0];
        if (!raw) {
            String fields = field(boundary, scribe ? "model_id" : "model", model);
            if (scribe) {
                fields += field(boundary, "tag_audio_events", "false")
                        + field(boundary, "timestamps_granularity", "none");
            }
            // xAI requires the audio part to come last.
            head = (fields + "--" + boundary + "\r\n"
                    + "Content-Disposition: form-data; name=\"file\"; filename=\"dictation.wav\"\r\n"
                    + "Content-Type: audio/wav\r\n\r\n").getBytes(StandardCharsets.US_ASCII);
            tail = ("\r\n--" + boundary + "--\r\n").getBytes(StandardCharsets.US_ASCII);
        }

        HttpsURLConnection request = (HttpsURLConnection) new URL(provider.endpoint).openConnection();
        active = request;
        try {
            check();
            request.setRequestMethod("POST");
            request.setInstanceFollowRedirects(false);
            request.setUseCaches(false);
            request.setConnectTimeout(15_000);
            request.setReadTimeout(120_000);
            request.setRequestProperty("Accept", "application/json");
            request.setRequestProperty("Content-Type", raw ? "audio/wav" : "multipart/form-data; boundary=" + boundary);
            if (scribe) request.setRequestProperty("xi-api-key", key);
            else request.setRequestProperty("Authorization", (raw ? "Token " : "Bearer ") + key);
            request.setDoOutput(true);
            request.setFixedLengthStreamingMode(head.length + clip.length() + tail.length);
            check();
            try (OutputStream out = new BufferedOutputStream(request.getOutputStream(), 32 * 1024) {
                @Override public void write(byte[] bytes, int offset, int length) throws IOException {
                    check();
                    super.write(bytes, offset, length);
                }
            }) {
                check();
                out.write(head);
                clip.writeWav(out);
                out.write(tail);
            }
            check();
            int status = request.getResponseCode();
            if (status != 200) throw new Rejected(provider, status);
            try (InputStream input = request.getInputStream()) {
                ByteArrayOutputStream response = new ByteArrayOutputStream();
                byte[] chunk = new byte[8192];
                int count;
                while ((count = input.read(chunk)) != -1) {
                    check();
                    if (response.size() + count > MAX_RESPONSE) throw new IOException();
                    response.write(chunk, 0, count);
                }
                return response.toString("UTF-8");
            }
        } finally {
            active = null;
            request.disconnect();
        }
    }

    private static String field(String boundary, String field, String value) {
        return "--" + boundary + "\r\nContent-Disposition: form-data; name=\""
                + field + "\"\r\n\r\n" + value + "\r\n";
    }

    static final class Rejected extends IOException {
        private static final long serialVersionUID = 1L;
        private final Provider provider;
        final int code;

        Rejected(Provider provider, int code) {
            this.provider = provider;
            this.code = code;
        }

        String hint() {
            if (provider == Provider.ELEVENLABS && code == 401) {
                return "Prüfe deinen ElevenLabs-Schlüssel, die Berechtigungen und dein Guthaben.";
            }
            switch (code) {
                case 401: case 403: return "Prüfe deinen API-Schlüssel und den Modellzugriff.";
                case 402: case 429: return "Prüfe dein Guthaben oder versuche es später erneut.";
                case 413: return "Die Aufnahme ist zu groß. Teile das Diktat auf.";
                default: return "Anfrage abgelehnt (HTTP " + code + ").";
            }
        }
    }
}

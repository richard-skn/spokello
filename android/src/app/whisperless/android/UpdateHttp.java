package app.whisperless.android;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.URI;
import java.net.URISyntaxException;
import java.net.URL;
import java.net.URLConnection;
import java.util.concurrent.TimeUnit;
import javax.net.ssl.HttpsURLConnection;

/** Read-only GitHub API. Never follow an API-provided URL with credentials attached. */
final class UpdateHttp {
    private static final String API = "https://api.github.com/repos/richard-skn/whisperless/releases";
    private final String token;
    private final Open network;
    private final long started = System.nanoTime();

    interface Open { URLConnection open(URL url) throws IOException; }

    static final class Denied extends IOException {
        private static final long serialVersionUID = 1L;
    }

    static boolean accepts(String input) {
        return input != null && input.matches("github_pat_[a-zA-Z0-9_]{20,240}");
    }

    UpdateHttp(String token, Open network) {
        if (token != null && !accepts(token)) throw new IllegalArgumentException();
        this.token = token;
        this.network = network;
    }

    byte[] releases() throws IOException {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        read(new URL(API + "?per_page=10"), false, false, 1024 * 1024, bytes);
        return bytes.toByteArray();
    }

    byte[] asset(long id, int limit) throws IOException {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        asset(id, limit, bytes);
        return bytes.toByteArray();
    }

    void asset(long id, long limit, OutputStream output) throws IOException {
        if (id <= 0 || limit <= 0 || limit > UpdateRelease.MAX_APK) throw new IOException();
        read(new URL(API + "/assets/" + id), true, false, limit, output);
    }

    private static URL redirect(String location) throws IOException {
        if (location == null || location.length() > 8192) throw new IOException();
        try {
            URI uri = new URI(location);
            String host = uri.getHost();
            if (!"https".equals(uri.getScheme()) || host == null || !host.equals(uri.getRawAuthority())
                    || uri.getRawFragment() != null || !uri.getPath().startsWith("/")
                    || !("release-assets.githubusercontent.com".equals(host)
                    || "objects.githubusercontent.com".equals(host)
                    || "github-releases.githubusercontent.com".equals(host))) throw new IOException();
            return uri.toURL();
        } catch (URISyntaxException malformed) {
            throw new IOException();
        }
    }

    private void active() throws IOException {
        if (Thread.currentThread().isInterrupted() || System.nanoTime() - started > TimeUnit.SECONDS.toNanos(90))
            throw new IOException();
    }

    private void read(URL url, boolean asset, boolean redirected, long limit, OutputStream out) throws IOException {
        active();
        HttpsURLConnection request = (HttpsURLConnection) network.open(url);
        URL next;
        try {
            request.setInstanceFollowRedirects(false);
            request.setUseCaches(false);
            request.setConnectTimeout(10_000);
            request.setReadTimeout(20_000);
            request.setRequestProperty("User-Agent", "Whisperless-Android");
            request.setRequestProperty("Accept-Encoding", "identity");
            request.setRequestProperty("Accept", asset ? "application/octet-stream" : "application/vnd.github+json");
            if (!redirected) {
                request.setRequestProperty("X-GitHub-Api-Version", "2026-03-10");
                if (token != null) request.setRequestProperty("Authorization", "Bearer " + token);
            }
            int code = request.getResponseCode();
            if (code == 401 || code == 403 || code == 404) throw new Denied();
            if (code == 302 && asset && !redirected) {
                next = redirect(request.getHeaderField("Location"));
            } else {
                if (code != 200 || request.getContentLengthLong() > limit) throw new IOException();
                try (InputStream input = request.getInputStream()) {
                    byte[] buffer = new byte[16 * 1024];
                    long total = 0;
                    int n;
                    while ((n = input.read(buffer)) != -1) {
                        active();
                        total += n;
                        if (total > limit) throw new IOException();
                        out.write(buffer, 0, n);
                    }
                }
                return;
            }
        } finally {
            request.disconnect();
        }
        read(next, true, true, limit, out);
    }
}

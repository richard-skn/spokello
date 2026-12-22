package app.whisperless.android;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.os.SystemClock;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.net.URL;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.security.GeneralSecurityException;
import java.util.Base64;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** One private cache slot and one worker for startup, scheduled checks and explicit user actions. */
final class Updates {
    static final ExecutorService WORKER = Executors.newSingleThreadExecutor();
    private static final int NOTICE = 410;
    private static final String CHANNEL = "updates";
    // A new process always checks, but rotation or repeated opens should not exhaust GitHub's quota.
    private static long lastCheck = -300_000;
    private final Context app;
    final SharedPreferences prefs;
    final Keys keys;
    private final File apk, partial;

    Updates(Context context) {
        app = context.getApplicationContext();
        prefs = app.getSharedPreferences("updates", Context.MODE_PRIVATE);
        keys = new Keys(prefs);
        apk = new File(app.getCacheDir(), "whisperless-update.apk");
        partial = new File(app.getCacheDir(), "whisperless-update.part");
    }

    void start() {
        WORKER.execute(() -> {
            UpdateJob.schedule(app, automatic());
            check(URL::openConnection, false);
        });
    }

    boolean automatic() { return prefs.getBoolean("automatic", true); }

    // Only a visible activity consumes the notice, never a background update job.
    @SuppressWarnings("deprecation")
    boolean openedRelease() {
        long previous = prefs.getLong("openedBuild", 0);
        if (previous >= Publisher.BUILD) return false;
        prefs.edit().putLong("openedBuild", Publisher.BUILD).apply();
        if (previous > 0) return true;
        // The previous APK may predate the per-build marker.
        try {
            PackageInfo info = app.getPackageManager().getPackageInfo(app.getPackageName(), 0);
            return info.lastUpdateTime > info.firstInstallTime;
        } catch (PackageManager.NameNotFoundException unavailable) {
            return false;
        }
    }

    void automatic(boolean enabled) {
        prefs.edit().putBoolean("automatic", enabled).apply();
        WORKER.execute(() -> {
            UpdateJob.schedule(app, enabled);
            lastCheck = -300_000;
            if (enabled) {
                check(URL::openConnection, false);
                return;
            }
            discard();
            status("Automatische Suche ausgeschaltet.");
        });
    }

    void status(String text) { prefs.edit().putString("status", text).apply(); }

    void credential(String token) {
        WORKER.execute(() -> {
            try {
                if (token == null) keys.removeGitHub();
                else keys.saveGitHub(token);
                discard();
                status(token == null ? "GitHub-Zugang entfernt." : "GitHub-Zugang gespeichert.");
                if (automatic()) check(URL::openConnection, true);
            } catch (GeneralSecurityException | IOException | RuntimeException invalid) {
                status("GitHub-Zugang konnte nicht geändert werden.");
            }
        });
    }

    private void discard() {
        apk.delete();
        partial.delete();
        prefs.edit().remove("tag").remove("manifest").remove("signature").remove("ready").apply();
        app.getSystemService(NotificationManager.class).cancel(NOTICE);
    }

    void replaced() {
        discard();
        prefs.edit().remove("session").remove("status").apply();
    }

    private long now() { return System.currentTimeMillis() / 1000; }

    private UpdateRelease cached() throws IOException, GeneralSecurityException {
        Base64.Decoder decoder = Base64.getDecoder();
        UpdateRelease release = UpdateCatalog.verified(prefs.getString("tag", ""),
                decoder.decode(prefs.getString("manifest", "")),
                decoder.decode(prefs.getString("signature", "")), now());
        validate(release, apk);
        return release;
    }

    private void validate(UpdateRelease release, File file) throws IOException, GeneralSecurityException {
        try (FileInputStream in = new FileInputStream(file)) { release.verify(in); }
        UpdateInstaller.verify(app, release, file);
    }

    void check(UpdateHttp.Open network, boolean manual) {
        partial.delete();
        UpdateRelease previous = null;
        if (apk.exists() || prefs.contains("ready")) {
            try {
                previous = cached();
            } catch (GeneralSecurityException | IOException | RuntimeException invalid) {
                discard();
                status("Die vorbereitete Version ist nicht mehr gültig.");
            }
        }
        if (!manual && (!automatic() || SystemClock.elapsedRealtime() - lastCheck < 300_000)) return;
        lastCheck = SystemClock.elapsedRealtime();
        status("Suche auf GitHub …");
        try {
            UpdateHttp http = new UpdateHttp(keys.readGitHub(), network);
            UpdateCatalog entry = UpdateCatalog.newest(http.releases(), Publisher.VERSION);
            if (entry == null) {
                status("Keine neuere signierte Android-Version gefunden.");
                return;
            }
            byte[] manifest = entry.manifest(http), signature = entry.signature(http);
            UpdateRelease release = UpdateCatalog.verified(entry.tag, manifest, signature, now());
            boolean download = release.needsDownload(Publisher.BUILD, previous);
            long id = entry.apkId(release.size);
            if (!manual && !automatic()) return;
            if (download) {
                status("Update wird geladen und geprüft …");
                try (FileOutputStream out = new FileOutputStream(partial)) {
                    http.asset(id, release.size, out);
                }
                validate(release, partial);
                if (Thread.currentThread().isInterrupted() || (!manual && !automatic())) return;
                Files.move(partial.toPath(), apk.toPath(), StandardCopyOption.ATOMIC_MOVE,
                        StandardCopyOption.REPLACE_EXISTING);
            }
            prefs.edit().putString("tag", entry.tag)
                    .putString("manifest", Base64.getEncoder().encodeToString(manifest))
                    .putString("signature", Base64.getEncoder().encodeToString(signature))
                    .putString("ready", release.version).apply();
            status("Update geprüft. Android fragt vor dem Installieren nach.");
            notifyReady();
        } catch (UpdateHttp.Denied denied) {
            status("GitHub hat den Zugriff abgelehnt. Für private Releases ist ein eigener Lesezugang nötig.");
        } catch (UpdateCatalog.Incomplete incomplete) {
            status("Die neuere Veröffentlichung auf GitHub ist für Android unvollständig. Versuche es später erneut.");
        } catch (GeneralSecurityException invalid) {
            status("Sicherheitsprüfung fehlgeschlagen. Prüfe Zugang, Gerätezeit und Herkunft des Updates.");
        } catch (IOException | RuntimeException unavailable) {
            status("Suche fehlgeschlagen. Prüfe Verbindung und Speicherplatz.");
        } finally {
            partial.delete();
        }
    }

    void notifications(boolean enabled) {
        prefs.edit().putBoolean("notifications", enabled).apply();
        if (enabled) notifyReady();
        else app.getSystemService(NotificationManager.class).cancel(NOTICE);
    }

    private void notifyReady() {
        String ready = prefs.getString("ready", "");
        if (ready.isEmpty() || ready.equals(prefs.getString("notified", ""))
                || !prefs.getBoolean("notifications", false)) return;
        NotificationManager manager = app.getSystemService(NotificationManager.class);
        if (!manager.areNotificationsEnabled()) return;
        try {
            manager.createNotificationChannel(new NotificationChannel(CHANNEL, "App-Updates",
                    NotificationManager.IMPORTANCE_LOW));
            PendingIntent open = PendingIntent.getActivity(app, 0,
                    new Intent(app, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                    PendingIntent.FLAG_IMMUTABLE);
            manager.notify(NOTICE, new Notification.Builder(app, CHANNEL)
                    .setSmallIcon(R.drawable.brand).setContentTitle("Spokello " + ready + " ist bereit")
                    .setContentText("Unter Einstellungen · App-Updates installieren.")
                    .setContentIntent(open).setOnlyAlertOnce(true).setAutoCancel(true).build());
            prefs.edit().putString("notified", ready).apply();
        } catch (SecurityException denied) {
            // The settings dialog always shows readiness, even without notification access.
        }
    }

    void install() {
        WORKER.execute(() -> {
            UpdateRelease release;
            try {
                release = cached();
            } catch (IOException | GeneralSecurityException | RuntimeException invalid) {
                discard();
                status("Update fehlt oder ist ungültig. Suche erneut.");
                return;
            }
            try {
                UpdateInstaller.request(app, prefs, release, apk);
            } catch (IOException | RuntimeException | GeneralSecurityException failed) {
                status("Android konnte die Installation nicht starten. Prüfe die Freigabe.");
            }
        });
    }
}

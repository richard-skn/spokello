package app.whisperless.android;

import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.content.pm.PackageInstaller;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.lang.ref.WeakReference;
import java.security.GeneralSecurityException;

/** Explicit approval via Android's installer. Neither a job nor a notification can initiate a session. */
public final class UpdateInstaller extends BroadcastReceiver {
    private static final String RESULT = "app.whisperless.android.INSTALL_RESULT";
    private static volatile WeakReference<MainActivity> visible = new WeakReference<>(null);

    static void foreground(MainActivity activity, boolean resumed) {
        if (resumed) visible = new WeakReference<>(activity);
        else if (visible.get() == activity) visible.clear();
    }

    private static byte[] signer(PackageInfo info) throws GeneralSecurityException {
        if (info.signingInfo == null) throw new GeneralSecurityException();
        Signature[] signatures = info.signingInfo.getApkContentsSigners();
        if (signatures == null || signatures.length != 1) throw new GeneralSecurityException();
        return signatures[0].toByteArray();
    }

    @SuppressWarnings("deprecation")
    static void verify(Context app, UpdateRelease release, File apk) throws GeneralSecurityException {
        PackageManager packages = app.getPackageManager();
        int flags = PackageManager.GET_SIGNING_CERTIFICATES;
        try {
            PackageInfo current = packages.getPackageInfo(app.getPackageName(), flags);
            PackageInfo next = packages.getPackageArchiveInfo(apk.getAbsolutePath(), flags);
            if (next == null) throw new GeneralSecurityException();
            release.requireUpgrade(current.getLongVersionCode(), app.getPackageName(), next.packageName,
                    next.versionName, next.getLongVersionCode(), signer(current), signer(next),
                    System.currentTimeMillis() / 1000);
        } catch (PackageManager.NameNotFoundException missing) {
            throw new GeneralSecurityException();
        }
    }

    static void request(Context app, SharedPreferences prefs, UpdateRelease release, File apk)
            throws IOException, GeneralSecurityException {
        PackageManager packages = app.getPackageManager();
        if (visible.get() == null || !packages.canRequestPackageInstalls()) throw new IOException();
        PackageInstaller installer = packages.getPackageInstaller();
        PackageInstaller.SessionParams params = new PackageInstaller.SessionParams(
                PackageInstaller.SessionParams.MODE_FULL_INSTALL);
        params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED);
        params.setAppPackageName(app.getPackageName());
        params.setSize(release.size);
        int prior = prefs.getInt("session", -1);
        if (prior >= 0 && installer.getSessionInfo(prior) != null) installer.abandonSession(prior);
        int id = installer.createSession(params);
        boolean submitted = false;
        try (PackageInstaller.Session session = installer.openSession(id)) {
            try (FileInputStream in = new FileInputStream(apk);
                 OutputStream out = session.openWrite("base.apk", 0, release.size)) {
                release.verifyAndCopy(in, out);
                session.fsync(out);
            }
            if (visible.get() == null || release.expires <= System.currentTimeMillis() / 1000)
                throw new GeneralSecurityException();
            Intent result = new Intent(app, UpdateInstaller.class).setAction(RESULT).setIdentifier(String.valueOf(id));
            // Target SDK 35+ requires a mutable status receiver. It is explicit and non-exported.
            PendingIntent callback = PendingIntent.getBroadcast(app, id, result,
                    PendingIntent.FLAG_MUTABLE | PendingIntent.FLAG_CANCEL_CURRENT);
            if (!prefs.edit().putInt("session", id).putString("status", "Warte auf Android …").commit())
                throw new IOException();
            session.commit(callback.getIntentSender());
            submitted = true;
        } finally {
            if (!submitted) {
                prefs.edit().remove("session").apply();
                installer.abandonSession(id);
            }
        }
    }

    @SuppressWarnings("deprecation")
    @Override public void onReceive(Context context, Intent result) {
        Updates updates = new Updates(context);
        if (Intent.ACTION_MY_PACKAGE_REPLACED.equals(result.getAction())) {
            updates.replaced();
            return;
        }
        int id = updates.prefs.getInt("session", -1);
        if (!RESULT.equals(result.getAction()) || id < 0 || !String.valueOf(id).equals(result.getIdentifier())
                || id != result.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, id)) return;
        int status = result.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE);
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            Intent confirm = result.getParcelableExtra(Intent.EXTRA_INTENT);
            MainActivity app = visible.get();
            if (app != null && confirm != null) {
                try {
                    app.startActivity(confirm);
                    return;
                } catch (RuntimeException blocked) {
                    // Never start an approval screen from the background.
                }
            }
            try {
                context.getPackageManager().getPackageInstaller().abandonSession(id);
            } catch (RuntimeException gone) {
                // Android may already have invalidated this session.
            }
        }
        updates.prefs.edit().remove("session").apply();
        if (status == PackageInstaller.STATUS_SUCCESS) updates.replaced();
        else if (status == PackageInstaller.STATUS_FAILURE_ABORTED) updates.status("Installation abgebrochen.");
        else updates.status("Android hat das Update nicht installiert. Prüfe Freigabe und Speicherplatz.");
    }
}

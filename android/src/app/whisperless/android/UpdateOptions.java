package app.whisperless.android;

import android.Manifest;
import android.app.AlertDialog;
import android.app.NotificationManager;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.TextView;
import java.net.URL;

final class UpdateOptions implements SharedPreferences.OnSharedPreferenceChangeListener {
    static final int PERMISSION = 2;
    private final MainActivity app;
    private final Updates updates;
    private final TextView status;
    private final Button install, access;
    private final CheckBox notifications;

    UpdateOptions(MainActivity app) {
        this.app = app;
        updates = app.updates;
        View view = app.getLayoutInflater().inflate(R.layout.updates, null);
        status = view.findViewById(R.id.update_status);
        install = view.findViewById(R.id.install);
        access = view.findViewById(R.id.access);
        notifications = view.findViewById(R.id.notifications);
        CheckBox automatic = view.findViewById(R.id.automatic);
        automatic.setChecked(updates.automatic());
        automatic.setOnClickListener(v -> updates.automatic(automatic.isChecked()));
        notifications.setOnClickListener(v -> notificationSetting());
        install.setOnClickListener(v -> install());
        access.setOnClickListener(v -> access());
        view.findViewById(R.id.check).setOnClickListener(v -> {
            v.setEnabled(false);
            Updates.WORKER.execute(() -> {
                try { updates.check(URL::openConnection, true); }
                finally { app.runOnUiThread(() -> v.setEnabled(true)); }
            });
        });
        view.addOnAttachStateChangeListener(new View.OnAttachStateChangeListener() {
            @Override public void onViewAttachedToWindow(View v) {
                updates.prefs.registerOnSharedPreferenceChangeListener(UpdateOptions.this);
                v.getViewTreeObserver().addOnWindowFocusChangeListener(focused -> { if (focused) render(); });
            }
            @Override public void onViewDetachedFromWindow(View v) {
                updates.prefs.unregisterOnSharedPreferenceChangeListener(UpdateOptions.this);
            }
        });
        render();
        app.show(new AlertDialog.Builder(app).setTitle("App-Updates").setView(view)
                .setPositiveButton("Fertig", null));
    }

    @Override public void onSharedPreferenceChanged(SharedPreferences prefs, String key) { render(); }

    private void render() {
        String ready = updates.prefs.getString("ready", "");
        String hint = updates.automatic() && !updates.prefs.getBoolean("scheduled", true)
                ? "\nAndroid erlaubt derzeit nur die Suche beim Öffnen." : "";
        String changes = Publisher.CHANGES.isEmpty() ? "" : Publisher.CHANGES + "\n\n";
        status.setText("Installiert · " + Publisher.VERSION + " (" + Publisher.BUILD + ")\n" + changes
                + updates.prefs.getString("status", "Du kannst jederzeit nach Updates suchen.") + hint);
        install.setVisibility(ready.isEmpty() ? View.GONE : View.VISIBLE);
        install.setText(app.getPackageManager().canRequestPackageInstalls()
                ? ready + " installieren" : ready + " · Installation erlauben");
        notifications.setChecked(updates.prefs.getBoolean("notifications", false)
                && app.getSystemService(NotificationManager.class).areNotificationsEnabled());
        access.setText(updates.keys.hasGitHub() ? "GitHub-Zugang verwalten" : "Privaten GitHub-Zugang einrichten");
    }

    private void notificationSetting() {
        if (!notifications.isChecked()) updates.notifications(false);
        else if (app.getSystemService(NotificationManager.class).areNotificationsEnabled()) updates.notifications(true);
        else if (Build.VERSION.SDK_INT >= 33) {
            app.requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, PERMISSION);
        } else {
            settings(new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, app.getPackageName()));
        }
    }

    private void install() {
        if (!app.getPackageManager().canRequestPackageInstalls()) {
            updates.status("Erlaube Spokello in Android die Installation und tippe danach auf Installieren.");
            settings(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:" + app.getPackageName())));
        } else updates.install();
    }

    private void settings(Intent intent) {
        try { app.startActivity(intent); }
        catch (RuntimeException denied) { updates.status("Öffne die Freigabe in den Android-Einstellungen."); }
    }

    private void access() {
        EditText input = (EditText) app.getLayoutInflater().inflate(R.layout.secret, null);
        input.setHint("Fine-grained Token");
        AlertDialog.Builder builder = new AlertDialog.Builder(app).setTitle("Private Releases")
                .setMessage("Nur für richard-skn/spokello mit Leserechten für „Contents“. "
                        + "Prüfe die Rechte auf GitHub. Der Zugang wird getrennt verschlüsselt.")
                .setView(input).setNegativeButton("Abbrechen", null).setPositiveButton("Speichern", null);
        if (updates.keys.hasGitHub()) builder.setNeutralButton("Entfernen", (d, i) -> updates.credential(null));
        AlertDialog dialog = app.show(builder);
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
            String value = input.getText().toString().trim();
            if (!UpdateHttp.accepts(value)) {
                input.setError("Nur ein persönliches Fine-grained Token von GitHub einfügen.");
                return;
            }
            updates.credential(value);
            dialog.dismiss();
        });
    }
}

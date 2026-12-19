package app.whisperless.android;

import android.app.AlertDialog;
import android.view.View;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.RadioGroup;
import android.widget.TextView;

final class Options {
    private final MainActivity app;
    private final AlertDialog dialog;
    private final EditText key;
    private final TextView notice, modelLabel;
    private final Button remove, sourceChoice, modelChoice;
    private Provider provider;
    private String model;

    Options(MainActivity app, Provider current, boolean hold) {
        this.app = app;
        View view = app.getLayoutInflater().inflate(R.layout.options, null);
        key = view.findViewById(R.id.key);
        notice = view.findViewById(R.id.notice);
        remove = view.findViewById(R.id.remove);
        sourceChoice = view.findViewById(R.id.source_choice);
        modelChoice = view.findViewById(R.id.model_choice);
        modelLabel = view.findViewById(R.id.model_label);
        RadioGroup gestures = view.findViewById(R.id.gestures);
        gestures.check(hold ? R.id.hold : R.id.toggle);
        sourceChoice.setOnClickListener(v -> pickProvider());
        modelChoice.setOnClickListener(v -> pickModel());
        Button updates = view.findViewById(R.id.updates);
        if (app.updates.prefs.contains("ready")) updates.setText("App-Updates · Update bereit");
        updates.setOnClickListener(v -> new UpdateOptions(app));
        select(current);

        dialog = app.show(new AlertDialog.Builder(app)
                .setTitle("Einstellungen").setView(view)
                .setNegativeButton("Abbrechen", null)
                .setPositiveButton("OK", null));
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
            String value = key.getText().toString().trim();
            if (provider != Provider.DEVICE && (!value.isEmpty() || !app.keys.has(provider))
                    && !provider.accepts(value)) {
                key.setError("Bitte nur den API-Schlüssel für " + provider.title + " einfügen.");
                key.requestFocus();
                return;
            }
            dialog.dismiss();
            app.configure(provider, model, gestures.getCheckedRadioButtonId() == R.id.hold, value, false);
        });
        remove.setOnClickListener(v -> app.show(new AlertDialog.Builder(app)
                .setTitle("Schlüssel für " + provider.title + " löschen?")
                .setMessage("Du brauchst ihn beim nächsten Cloud-Diktat wieder.")
                .setNegativeButton("Abbrechen", null)
                .setPositiveButton("Löschen", (confirm, button) -> {
                    dialog.dismiss();
                    app.configure(provider, model, hold, "", true);
                })));
    }

    private void pickProvider() {
        Provider[] providers = Provider.values();
        String[] names = new String[providers.length];
        for (int i = 0; i < names.length; i++) names[i] = providers[i].title;
        app.show(new AlertDialog.Builder(app).setTitle("Spracherkennung")
                .setSingleChoiceItems(names, provider.ordinal(), (picker, i) -> {
                    if (provider != providers[i]) select(providers[i]);
                    picker.dismiss();
                }).setNegativeButton("Abbrechen", null));
    }

    private void pickModel() {
        app.show(new AlertDialog.Builder(app).setTitle(provider.title)
                .setSingleChoiceItems(provider.models.toArray(new String[0]), provider.models.indexOf(model),
                        (picker, i) -> {
                            model = provider.models.get(i);
                            modelChoice.setText(model);
                            picker.dismiss();
                        }).setNegativeButton("Abbrechen", null));
    }

    private void select(Provider target) {
        provider = target;
        model = app.selectedModel(target);
        sourceChoice.setText(target.title);
        key.getText().clear();
        key.setError(null);
        key.clearFocus();
        boolean cloud = target != Provider.DEVICE;
        boolean saved = cloud && app.keys.has(target);
        key.setVisibility(cloud ? View.VISIBLE : View.GONE);
        modelLabel.setVisibility(cloud ? View.VISIBLE : View.GONE);
        modelChoice.setVisibility(cloud ? View.VISIBLE : View.GONE);
        modelChoice.setText(model);
        boolean choice = target.models.size() > 1;
        modelChoice.setClickable(choice);
        modelChoice.setFocusable(choice);
        modelChoice.setCompoundDrawablesRelativeWithIntrinsicBounds(0, 0, choice ? R.drawable.chevron : 0, 0);
        remove.setVisibility(saved ? View.VISIBLE : View.GONE);
        if (cloud) {
            key.setHint(saved ? "Gespeichert · zum Ändern einfügen" : "API-Schlüssel für " + target.title);
            String storage = target == Provider.ELEVENLABS ? " Ton und Text können gespeichert werden." : "";
            notice.setText("Erst nach Bestätigung gehen Ton und Schlüssel an " + target.title
                    + ". Kosten sind möglich." + storage + " Den Schlüssel speichert die App verschlüsselt.");
        } else {
            notice.setText(DeviceSpeech.available(app)
                    ? "Android erkennt die Systemsprache lokal und kann bei Sprechpausen stoppen."
                    : "Auf diesem Gerät ist keine lokale Spracherkennung verfügbar.");
        }
    }
}

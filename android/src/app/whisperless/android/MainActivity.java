package app.whisperless.android;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.ClipDescription;
import android.content.ClipboardManager;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.graphics.Insets;
import android.graphics.Rect;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.PersistableBundle;
import android.os.SystemClock;
import android.provider.Settings;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.ImageButton;
import android.widget.TextView;
import android.widget.Toast;
import android.window.OnBackInvokedDispatcher;
import java.io.IOException;
import java.security.GeneralSecurityException;
import java.util.ArrayList;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import org.json.JSONException;

public final class MainActivity extends Activity {
    private enum State { IDLE, SAVING, RECORDING, FINISHING, CONFIRM, UPLOADING }

    private final Handler ui = new Handler(Looper.getMainLooper());
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final ArrayList<AlertDialog> dialogs = new ArrayList<>();
    private State state = State.IDLE;
    private SharedPreferences prefs;
    Keys keys;
    Updates updates;
    private Provider provider;
    private String model;
    private boolean localAvailable;
    private boolean hold;
    private boolean holding;
    private boolean capturedTouch;
    private final Rect pressedArea = new Rect();
    private boolean permissionDenied;
    private String notice;
    private long start;

    private DeviceSpeech speech;
    private VoiceRecorder recorder;
    private VoiceClip pending;
    private Upload upload;

    private WaveView wave;
    private ImageButton settings;
    private TextView source, status, hint;
    private Button action, cancel, clear, copy, share;
    private EditText draft;

    @SuppressWarnings("deprecation")
    @Override protected void onCreate(Bundle savedState) {
        super.onCreate(savedState);
        getWindow().setDecorFitsSystemWindows(false);
        setContentView(R.layout.main);
        View screen = findViewById(R.id.screen);
        screen.setOnApplyWindowInsetsListener((view, window) -> {
            Insets bars = window.getInsets(WindowInsets.Type.systemBars()
                    | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
            int max = Math.round(getResources().getDisplayMetrics().density * 580);
            int margin = Math.max(0, (view.getWidth() - bars.left - bars.right - max) / 2);
            view.setPadding(bars.left + margin, bars.top, bars.right + margin, bars.bottom);
            return WindowInsets.CONSUMED;
        });
        screen.addOnLayoutChangeListener((v, l, t, r, b, oldL, oldT, oldR, oldB) -> {
            if (r - l != oldR - oldL) v.requestApplyInsets();
        });
        prefs = getSharedPreferences("preferences", MODE_PRIVATE);
        keys = new Keys(prefs);
        updates = new Updates(this);
        updates.start();
        wave = findViewById(R.id.wave);
        source = findViewById(R.id.provider);
        status = findViewById(R.id.status);
        hint = findViewById(R.id.hint);
        settings = findViewById(R.id.settings);
        action = findViewById(R.id.action);
        cancel = findViewById(R.id.cancel);
        draft = findViewById(R.id.draft);
        clear = findViewById(R.id.clear);
        copy = findViewById(R.id.copy);
        share = findViewById(R.id.share);

        settings.setOnClickListener(v -> options());
        action.setOnClickListener(v -> press());
        action.setOnTouchListener(this::touch);
        cancel.setOnClickListener(v -> discard("Aufnahme verworfen."));
        clear.setOnClickListener(v -> show(new AlertDialog.Builder(this)
                .setTitle("Entwurf leeren?").setMessage("Der Text lässt sich danach nicht wiederherstellen.")
                .setNegativeButton("Abbrechen", null)
                .setPositiveButton("Leeren", (dialog, button) -> {
                    draft.setText("");
                    notice = null;
                    render();
                })));
        copy.setOnClickListener(v -> copyDraft());
        share.setOnClickListener(v -> shareDraft());
        draft.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence text, int start, int count, int after) {
                if (after > 0) getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
            }
            @Override public void onTextChanged(CharSequence text, int start, int before, int count) {}
            @Override public void afterTextChanged(Editable text) {
                if (text.length() == 0) getWindow().clearFlags(WindowManager.LayoutParams.FLAG_SECURE);
                updateButtons();
            }
        });
        Object previous = getLastNonConfigurationInstance();
        if (previous instanceof String) draft.setText((String) previous);
        if (Build.VERSION.SDK_INT >= 33) {
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                    OnBackInvokedDispatcher.PRIORITY_DEFAULT, this::back);
        }
    }

    // Keep a draft across rotation, but never put it into the system's saved-state bundle.
    @SuppressWarnings("deprecation")
    @Override public Object onRetainNonConfigurationInstance() {
        return draft.getText().toString();
    }

    @SuppressWarnings("deprecation")
    @Override public void onBackPressed() {
        back();
    }

    private void back() {
        if (state == State.IDLE || state == State.SAVING) moveTaskToBack(true);
        else discard("Abgebrochen.");
    }

    @Override protected void onResume() {
        super.onResume();
        UpdateInstaller.foreground(this, true);
        refresh();
        if (state == State.IDLE && dialogs.isEmpty() && updates.openedRelease()) {
            AlertDialog.Builder notice = new AlertDialog.Builder(this)
                    .setTitle("Spokello " + Publisher.VERSION + " ist installiert")
                    .setPositiveButton("Fertig", null);
            if (!Publisher.CHANGES.isEmpty()) notice.setMessage(Publisher.CHANGES);
            show(notice);
        }
    }

    @Override protected void onPause() {
        UpdateInstaller.foreground(this, false);
        if (state != State.IDLE && state != State.SAVING) {
            discard("Abgebrochen, weil Spokello den Vordergrund verlassen hat.");
        }
        super.onPause();
    }

    @Override protected void onDestroy() {
        for (AlertDialog dialog : new ArrayList<>(dialogs)) dialog.dismiss();
        dialogs.clear();
        worker.shutdown();
        super.onDestroy();
    }

    AlertDialog show(AlertDialog.Builder builder) {
        AlertDialog dialog = builder.create();
        dialogs.add(dialog);
        dialog.setOnDismissListener(d -> {
            dialogs.remove(dialog);
            EditText field = dialog.findViewById(R.id.key);
            if (field != null) field.getText().clear();
        });
        dialog.show();
        return dialog;
    }

    private void refresh() {
        try {
            provider = Provider.valueOf(prefs.getString("provider", Provider.DEVICE.name()));
        } catch (IllegalArgumentException badSetting) {
            provider = Provider.DEVICE;
        }
        localAvailable = DeviceSpeech.available(this);
        model = selectedModel(provider);
        hold = prefs.getBoolean("hold", false);
        render();
    }

    private void options() {
        if (state == State.IDLE) new Options(this, provider, hold);
    }

    String selectedModel(Provider target) {
        if (target == Provider.DEVICE) return "";
        String saved = prefs.getString("model." + target.name(), "");
        return target.models.contains(saved) ? saved : target.models.get(0);
    }

    void configure(Provider target, String selected, boolean useHold, String token, boolean remove) {
        state = State.SAVING;
        render();
        worker.execute(() -> {
            try {
                if (remove) keys.remove(target);
                else {
                    if (!token.isEmpty()) keys.save(target, token);
                    if (!prefs.edit().putString("provider", target.name())
                            .putString("model." + target.name(), selected)
                            .putBoolean("hold", useHold).commit()) throw new IOException();
                }
                ui.post(() -> configured(remove ? "Schlüssel gelöscht." : null));
            } catch (GeneralSecurityException | IOException | RuntimeException error) {
                ui.post(() -> configured("Änderung fehlgeschlagen. Prüfe deine Einstellungen."));
            }
        });
    }

    private void configured(String text) {
        if (isDestroyed()) return;
        state = State.IDLE;
        notice = text;
        refresh();
    }

    private boolean configured() {
        return provider == Provider.DEVICE ? localAvailable : keys.has(provider);
    }

    private boolean permission() {
        return checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED;
    }

    private boolean openSettings() {
        return permissionDenied && !shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO);
    }

    @Override public void onRequestPermissionsResult(int code, String[] names, int[] granted) {
        super.onRequestPermissionsResult(code, names, granted);
        if (code == UpdateOptions.PERMISSION) {
            updates.notifications(granted.length > 0 && granted[0] == PackageManager.PERMISSION_GRANTED);
            return;
        }
        if (code != 1) return;
        permissionDenied = !permission();
        notice = permissionDenied ? "Ohne Freigabe bleibt das Mikrofon aus." : null;
        render();
    }

    private void press() {
        if (state == State.RECORDING) finishRecording();
        else if (state == State.CONFIRM) submit();
        else if (state == State.UPLOADING || state == State.FINISHING) discard("Abgebrochen.");
        else if (state == State.IDLE) {
            if (!configured()) options();
            else if (!permission()) {
                if (openSettings()) {
                    startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:" + getPackageName())));
                } else {
                    requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, 1);
                }
            } else begin();
        }
    }

    // Physical touch supports holding. Keyboard and TalkBack clicks always toggle.
    private boolean touch(View view, MotionEvent event) {
        int eventType = event.getActionMasked();
        if (eventType == MotionEvent.ACTION_DOWN) {
            capturedTouch = false;
            if (!hold || state != State.IDLE || !configured() || !permission()) return false;
            // Status text can reflow at larger font scales. Keep the original touch target.
            int[] position = new int[2];
            view.getLocationOnScreen(position);
            pressedArea.set(position[0], position[1], position[0] + view.getWidth(), position[1] + view.getHeight());
            int slop = ViewConfiguration.get(this).getScaledTouchSlop();
            pressedArea.inset(-slop, -slop);
            source.setMinimumHeight(source.getHeight());
            status.setMinimumHeight(status.getHeight());
            hint.setMinimumHeight(hint.getHeight());
            capturedTouch = true;
            holding = true;
            view.setPressed(true);
            view.getParent().requestDisallowInterceptTouchEvent(true);
            begin();
            return true;
        }
        if (!capturedTouch) return false;
        if (eventType == MotionEvent.ACTION_UP || eventType == MotionEvent.ACTION_CANCEL) {
            capturedTouch = false;
            view.getParent().requestDisallowInterceptTouchEvent(false);
        }
        if (!holding) return true;
        boolean outside = !pressedArea.contains((int) event.getRawX(), (int) event.getRawY());
        if (eventType == MotionEvent.ACTION_CANCEL || eventType == MotionEvent.ACTION_POINTER_DOWN || outside) {
            discard("Aufnahme verworfen.");
        } else if (eventType == MotionEvent.ACTION_UP) {
            release();
            finishRecording();
        }
        return true;
    }

    private void release() {
        if (holding) {
            holding = false;
            source.setMinimumHeight(0);
            status.setMinimumHeight(0);
            hint.setMinimumHeight(0);
            action.setPressed(false);
        }
    }

    private void begin() {
        getSystemService(InputMethodManager.class).hideSoftInputFromWindow(draft.getWindowToken(), 0);
        draft.clearFocus();
        notice = null;
        start = SystemClock.elapsedRealtime();
        state = State.RECORDING;
        render();
        tick.run();
        if (provider == Provider.DEVICE) {
            speech = new DeviceSpeech() {
                @Override public void onRmsChanged(float rms) {
                    if (speech == this) wave.level((rms + 2) / 12f);
                }
                @Override public void onEndOfSpeech() {
                    if (speech == this && state == State.RECORDING) finishing();
                }
                @Override void result(String text) {
                    if (speech == this) append(text);
                }
                @Override void failure(String message) {
                    if (speech == this) discard(message);
                }
            };
            try {
                speech.start(this);
            } catch (RuntimeException unavailable) {
                discard("Lokale Erkennung nicht verfügbar.");
            }
        } else {
            VoiceRecorder current = new VoiceRecorder();
            recorder = current;
            worker.execute(() -> {
                try {
                    VoiceClip clip = current.record(level -> ui.post(() -> {
                        if (recorder == current) wave.level(level);
                    }));
                    ui.post(() -> recorded(current, clip));
                } catch (RuntimeException unavailable) {
                    ui.post(() -> {
                        if (recorder == current) discard("Das Mikrofon ist nicht verfügbar.");
                    });
                }
            });
        }
    }

    private final Runnable tick = new Runnable() {
        @Override public void run() {
            if (state != State.RECORDING) return;
            long seconds = (SystemClock.elapsedRealtime() - start) / 1000;
            source.setText(provider.title + " · " + duration(seconds));
            if (seconds >= VoiceClip.MAX_SECONDS) finishRecording();
            else ui.postDelayed(this, 1000);
        }
    };

    private static String duration(long seconds) {
        return String.format(Locale.ROOT, "%d:%02d", seconds / 60, seconds % 60);
    }

    private void finishRecording() {
        if (state != State.RECORDING) return;
        finishing();
        if (recorder != null) recorder.stop();
        if (speech != null) {
            try {
                speech.finish();
            } catch (RuntimeException unavailable) {
                discard("Lokale Erkennung fehlgeschlagen.");
            }
        }
    }

    private void finishing() {
        release();
        ui.removeCallbacks(tick);
        state = State.FINISHING;
        render();
        ui.postDelayed(timeout, 20_000);
    }

    private final Runnable timeout = () -> discard("Zeit abgelaufen. Versuche es noch einmal.");

    private void recorded(VoiceRecorder current, VoiceClip clip) {
        if (recorder != current) {
            clip.close();
            return;
        }
        release();
        ui.removeCallbacks(tick);
        ui.removeCallbacks(timeout);
        recorder = null;
        pending = clip;
        if (clip.problem() != null) {
            discard(clip.problem());
            return;
        }
        state = State.CONFIRM;
        render();
    }

    private void submit() {
        VoiceClip audio = pending;
        pending = null;
        Upload current = new Upload();
        upload = current;
        state = State.UPLOADING;
        render();
        ui.postDelayed(timeout, 120_000);
        Provider target = provider;
        String selected = model;
        worker.execute(() -> {
            try (VoiceClip clip = audio) {
                String token = keys.read(target);
                String text = Transcript.parse(current.send(target, selected, token, clip), target, selected);
                ui.post(() -> {
                    if (current == upload) append(text);
                });
            } catch (Upload.Rejected error) {
                failed(current, error.hint());
            } catch (GeneralSecurityException | IllegalArgumentException invalid) {
                failed(current, "Speichere den Schlüssel in den Einstellungen erneut.");
            } catch (JSONException invalid) {
                failed(current, "Die Antwort enthält kein gültiges Diktat.");
            } catch (IOException | RuntimeException error) {
                failed(current, "Übertragung fehlgeschlagen. Prüfe deine Verbindung.");
            }
        });
    }

    private void failed(Upload current, String problem) {
        ui.post(() -> {
            if (current == upload) discard(problem);
        });
    }

    private void append(String text) {
        Editable content = draft.getText();
        if (content.length() > 0 && content.charAt(content.length() - 1) != '\n') content.append('\n');
        content.append(text);
        draft.setSelection(content.length());
        discard("Text zum Entwurf hinzugefügt.");
    }

    private void discard(String message) {
        release();
        ui.removeCallbacks(tick);
        ui.removeCallbacks(timeout);
        if (speech != null) {
            DeviceSpeech previous = speech;
            speech = null;
            previous.close();
        }
        if (recorder != null) recorder.stop();
        recorder = null;
        if (pending != null) pending.close();
        pending = null;
        if (upload != null) upload.cancel();
        upload = null;
        state = State.IDLE;
        notice = message;
        render();
    }

    private void render() {
        boolean idle = state == State.IDLE;
        settings.setEnabled(idle);
        settings.setAlpha(idle ? 1f : 0.45f);
        draft.setEnabled(idle);
        updateButtons();
        wave.state(state == State.RECORDING, state == State.FINISHING || state == State.UPLOADING);
        source.setText(provider.title + " · " + (provider == Provider.DEVICE
                ? Locale.getDefault().getDisplayLanguage(Locale.GERMAN) : model));
        action.setEnabled(state != State.SAVING);
        cancel.setVisibility(state == State.RECORDING || state == State.CONFIRM ? View.VISIBLE : View.GONE);
        cancel.setText(state == State.CONFIRM ? "Aufnahme verwerfen" : "Abbrechen");
        switch (state) {
            case SAVING:
                display("Einstellungen", "Änderungen werden gespeichert.", "Speichern …");
                break;
            case RECORDING:
                display("Aufnahme läuft", holding ? "Zum Abbrechen den Finger von der Taste ziehen."
                        : "Du kannst jederzeit abbrechen.", holding ? "Zum Stoppen loslassen" : "Diktat stoppen");
                break;
            case FINISHING:
                display("Einen Moment", provider == Provider.DEVICE ? "Android erkennt deinen Text."
                        : "Die Aufnahme wird geprüft.", "Abbrechen");
                break;
            case CONFIRM:
                display("Aufnahme bereit · " + duration(pending.seconds()),
                        "Dein Ton liegt noch auf dem Gerät. Die Übertragung kann Kosten verursachen.",
                        "An " + provider.title + " übertragen");
                break;
            case UPLOADING:
                display("Text wird erkannt", "Bereits übertragener Ton lässt sich nicht zurückholen.", "Abbrechen");
                break;
            case IDLE:
                if (!configured()) {
                    display(provider == Provider.DEVICE ? "Lokale Erkennung fehlt" : "API-Schlüssel fehlt",
                            notice != null ? notice : "Du kannst einen eigenen Cloud-Zugang einrichten.",
                            provider == Provider.DEVICE ? "Anbieter wählen" : "Schlüssel einrichten");
                } else if (!permission()) {
                    display("Mikrofon freigeben", notice != null ? notice
                            : "Die Aufnahme startet erst beim nächsten Tastendruck.",
                            openSettings() ? "App-Einstellungen öffnen" : "Zugriff erlauben");
                } else {
                    display("Bereit zum Diktieren", notice != null ? notice : provider == Provider.DEVICE
                            ? "Android erkennt deine Sprache lokal und kann bei Pausen stoppen."
                            : "Du entscheidest nach der Aufnahme, ob du den Ton überträgst.",
                            hold ? "Zum Sprechen halten" : "Diktat starten");
                }
        }
    }

    private void display(String title, String detail, String label) {
        status.setText(title);
        hint.setText(detail);
        action.setText(label);
    }

    private void updateButtons() {
        boolean available = state == State.IDLE && draft.length() > 0;
        clear.setEnabled(available);
        copy.setEnabled(available);
        share.setEnabled(available);
    }

    private void copyDraft() {
        if (!fitsTransfer()) return;
        ClipData clip = ClipData.newPlainText("Spokello", draft.getText().toString());
        PersistableBundle metadata = new PersistableBundle();
        metadata.putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true);
        clip.getDescription().setExtras(metadata);
        try {
            getSystemService(ClipboardManager.class).setPrimaryClip(clip);
            if (Build.VERSION.SDK_INT < 33) Toast.makeText(this, "Kopiert", Toast.LENGTH_SHORT).show();
        } catch (SecurityException denied) {
            Toast.makeText(this, "Die Zwischenablage ist gesperrt.", Toast.LENGTH_SHORT).show();
        }
    }

    private boolean fitsTransfer() {
        // Keep the chooser and clipboard transactions comfortably below Binder's shared buffer.
        if (draft.length() <= 100_000) return true;
        Toast.makeText(this, "Entwurf zu lang. Kopiere einzelne Abschnitte im Textfeld.", Toast.LENGTH_LONG).show();
        return false;
    }

    private void shareDraft() {
        if (!fitsTransfer()) return;
        Intent share = new Intent(Intent.ACTION_SEND).setType("text/plain")
                .putExtra(Intent.EXTRA_TEXT, draft.getText().toString());
        try {
            startActivity(Intent.createChooser(share, "Entwurf teilen"));
        } catch (ActivityNotFoundException | SecurityException unavailable) {
            Toast.makeText(this, "Keine App zum Teilen verfügbar.", Toast.LENGTH_SHORT).show();
        }
    }
}

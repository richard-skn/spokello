package app.whisperless.android;

import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.speech.RecognitionListener;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;
import java.util.ArrayList;
import java.util.Locale;

/** Only the on-device factory is allowed. Never fall back to the general system recognizer. */
abstract class DeviceSpeech implements RecognitionListener {
    private SpeechRecognizer recognizer;

    static boolean available(Context context) {
        try {
            return SpeechRecognizer.isOnDeviceRecognitionAvailable(context);
        } catch (RuntimeException unavailable) {
            return false;
        }
    }

    void start(Context context) {
        recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(context);
        recognizer.setRecognitionListener(this);
        Intent intent = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE, Locale.getDefault().toLanguageTag())
                .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1);
        recognizer.startListening(intent);
    }

    void finish() {
        recognizer.stopListening();
    }

    void close() {
        if (recognizer != null) {
            recognizer.cancel();
            recognizer.destroy();
            recognizer = null;
        }
    }

    abstract void result(String text);
    abstract void failure(String hint);

    @Override public void onResults(Bundle response) {
        ArrayList<String> choices = response == null ? null
                : response.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
        if (choices == null || choices.isEmpty() || choices.get(0) == null
                || choices.get(0).trim().isEmpty()) {
            failure("Kein Text erkannt. Versuche es noch einmal.");
        } else {
            result(choices.get(0).trim());
        }
    }

    @Override public void onError(int error) {
        switch (error) {
            case SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS:
                failure("Prüfe die Mikrofonfreigabe in den App-Einstellungen.");
                break;
            case SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED:
            case SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE:
                failure("Das Sprachpaket fehlt. Prüfe die Spracherkennung in Android.");
                break;
            case SpeechRecognizer.ERROR_AUDIO:
            case SpeechRecognizer.ERROR_RECOGNIZER_BUSY:
                failure("Das Mikrofon ist gerade nicht verfügbar.");
                break;
            case SpeechRecognizer.ERROR_SPEECH_TIMEOUT:
            case SpeechRecognizer.ERROR_NO_MATCH:
                failure("Keine Sprache erkannt. Versuche es noch einmal.");
                break;
            default:
                failure("Lokale Erkennung fehlgeschlagen. Prüfe den Sprachdienst in Android.");
        }
    }

    @Override public void onReadyForSpeech(Bundle params) {}
    @Override public void onBeginningOfSpeech() {}
    @Override public void onBufferReceived(byte[] buffer) {}
    @Override public void onPartialResults(Bundle partialResults) {}
    @Override public void onEvent(int eventType, Bundle params) {}
}

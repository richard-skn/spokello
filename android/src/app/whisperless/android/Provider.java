package app.whisperless.android;

import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

enum Provider {
    DEVICE("Auf diesem Gerät", ""),
    OPENAI("OpenAI", "https://api.openai.com/v1/audio/transcriptions",
            "gpt-transcribe", "gpt-4o-mini-transcribe", "gpt-4o-transcribe", "whisper-1"),
    ELEVENLABS("ElevenLabs", "https://api.elevenlabs.io/v1/speech-to-text", "scribe_v3", "scribe_v2"),
    GROQ("Groq", "https://api.groq.com/openai/v1/audio/transcriptions",
            "whisper-large-v3-turbo", "whisper-large-v3"),
    MISTRAL("Mistral", "https://api.mistral.ai/v1/audio/transcriptions",
            "voxtral-mini-transcribe-3", "voxtral-small-transcribe-3"),
    DEEPGRAM("Deepgram", "https://api.deepgram.com/v1/listen"
            + "?model=nova-3&language=multi&punctuate=true&mip_opt_out=true", "nova-3"),
    XAI("xAI", "https://api.x.ai/v1/stt", "grok-voice-transcribe-2.0");

    private static final String[] REJECTED_PREFIXES = {
            "sk-admin-", "sutkn_", // Administrative credentials and single-use tokens.
            "ghp_", "github_pat_", "ghs_", "gho_", "ghu_", "ghr_",
            "glpat-", "gloas-", "gldt-", "glrt-", "glrtr-", "glcbt-", "gljsrt-", "glptt-",
            "glft-", "glimt-", "glagent-", "glwt-", "glsoat-", "glffct-"
    };

    final String title;
    final List<String> models;
    final String endpoint;

    Provider(String title, String endpoint, String... models) {
        this.title = title;
        this.models = Collections.unmodifiableList(Arrays.asList(models));
        this.endpoint = endpoint;
    }

    boolean matches(String requested, String actual) {
        if (!models.contains(requested)) return false;
        if (requested.equals(actual)) return true;
        if (this == MISTRAL) return actual.equals(requested + "-0");
        return this == OPENAI && actual.matches(requested + "-[0-9]{4}-[0-9]{2}-[0-9]{2}");
    }

    // Reject recognizable paste errors. An unknown prefix never determines the destination.
    boolean accepts(String key) {
        if (this == DEVICE || key.isEmpty() || key.length() > 1024) return false;
        for (int i = 0; i < key.length(); i++) {
            char c = key.charAt(i);
            if (c < 33 || c > 126 || c == '"' || c == '\'' || c == ':') return false;
        }
        int padding = key.indexOf('=');
        if (padding >= 0 && (padding == 0 || !key.substring(padding).matches("={1,2}"))) return false;
        String lower = key.toLowerCase(Locale.ROOT);
        for (String prefix : REJECTED_PREFIXES) if (lower.startsWith(prefix)) return false;
        if (lower.contains("-glpat-")) return false;
        if (lower.startsWith("sk-")) return this == OPENAI;
        if (lower.startsWith("sk_")) return this == ELEVENLABS;
        if (lower.startsWith("gsk_")) return this == GROQ;
        if (lower.startsWith("xai-")) return this == XAI;
        return true;
    }
}

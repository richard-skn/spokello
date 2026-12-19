package app.whisperless.android;

import java.io.IOException;
import java.io.OutputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** Mono PCM, kept in small blocks to avoid copying an entire dictation during upload. */
final class VoiceClip implements AutoCloseable {
    static final int MAX_SECONDS = 8 * 60;
    private final int rate;
    private final List<byte[]> frames = new ArrayList<>();
    private int bytes;
    private int audible;

    VoiceClip(int rate) {
        this.rate = rate;
    }

    int length() {
        return 44 + bytes;
    }

    int seconds() {
        return (bytes + rate * 2 - 1) / (rate * 2);
    }

    boolean full() {
        return bytes >= rate * 2 * MAX_SECONDS;
    }

    // AudioRecord provides one 20 ms frame at a time. Match the Rust sound check.
    float append(short[] samples, int count) {
        if (count <= 0 || count > rate / 50 || count > samples.length || full()) {
            throw new IllegalArgumentException();
        }
        count = Math.min(count, rate * MAX_SECONDS - bytes / 2);
        byte[] frame = new byte[count * 2];
        long energy = 0;
        for (int i = 0; i < count; i++) {
            int s = samples[i];
            energy += s * s;
            frame[i * 2] = (byte) s;
            frame[i * 2 + 1] = (byte) (s >> 8);
        }
        if (count == rate / 50 && energy > count * 36 * 36) audible++;
        frames.add(frame);
        bytes += frame.length;
        return (float) Math.min(1.0, Math.sqrt(energy / (double) count) / 3500.0);
    }

    String problem() {
        if (bytes < rate / 6 * 2) return "Zu kurz. Sprich etwas länger.";
        if (audible < 3) return "Kaum Ton. Prüfe dein Mikrofon und versuche es erneut.";
        return null;
    }

    void writeWav(OutputStream out) throws IOException {
        if (problem() != null) throw new IllegalStateException();
        ByteBuffer header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN);
        header.putInt(0x46464952).putInt(36 + bytes).putInt(0x45564157); // RIFF, WAVE
        header.putInt(0x20746d66).putInt(16).putShort((short) 1).putShort((short) 1); // fmt, PCM
        header.putInt(rate).putInt(rate * 2).putShort((short) 2).putShort((short) 16);
        header.putInt(0x61746164).putInt(bytes); // data
        out.write(header.array());
        for (byte[] frame : frames) out.write(frame);
    }

    @Override public void close() {
        for (byte[] frame : frames) Arrays.fill(frame, (byte) 0);
        frames.clear();
        bytes = audible = 0;
    }
}

package app.whisperless.android;

import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import java.util.Arrays;
import java.util.function.Consumer;

final class VoiceRecorder {
    private volatile boolean stop;

    void stop() {
        stop = true;
    }

    private AudioRecord open() {
        for (int rate : new int[]{24_000, 16_000}) {
            int buffer = AudioRecord.getMinBufferSize(rate,
                    AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
            if (buffer <= 0) continue;
            AudioRecord mic = new AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION,
                    rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
                    Math.max(buffer, rate / 5));
            if (mic.getState() == AudioRecord.STATE_INITIALIZED) return mic;
            mic.release();
        }
        throw new IllegalStateException();
    }

    VoiceClip record(Consumer<Float> meter) {
        if (stop) throw new IllegalStateException();
        AudioRecord mic = open();
        int rate = mic.getSampleRate();
        VoiceClip clip = new VoiceClip(rate);
        short[] frame = new short[rate / 50];
        int frames = 0;
        try {
            if (stop) return clip;
            mic.startRecording();
            if (mic.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING) {
                throw new IllegalStateException();
            }
            while (!stop && !clip.full()) {
                int count = mic.read(frame, 0, frame.length, AudioRecord.READ_BLOCKING);
                if (count <= 0) throw new IllegalStateException();
                float level = clip.append(frame, count);
                if (frames++ % 3 == 0) meter.accept(level);
            }
            mic.stop();
            return clip;
        } catch (RuntimeException e) {
            clip.close();
            throw e;
        } finally {
            mic.release();
            Arrays.fill(frame, (short) 0);
        }
    }
}

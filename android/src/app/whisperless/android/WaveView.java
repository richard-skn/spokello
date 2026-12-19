package app.whisperless.android;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.util.AttributeSet;
import android.view.View;

public final class WaveView extends View {
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private boolean listening;
    private boolean processing;
    private float meter;
    private float phase;

    public WaveView(Context context, AttributeSet attrs) {
        super(context, attrs);
    }

    void state(boolean recording, boolean working) {
        listening = recording;
        processing = working;
        meter = phase = 0;
        invalidate();
    }

    void level(float value) {
        if (!listening || !ValueAnimator.areAnimatorsEnabled()) return;
        float amount = Math.max(0, Math.min(1, value));
        meter += (amount - meter) * (amount > meter ? 0.68f : 0.20f);
        phase += 0.24f;
        invalidate();
    }

    @Override protected void onDraw(Canvas canvas) {
        float scale = Math.min(getWidth() / 102f, getHeight() / 54f);
        canvas.translate(getWidth() / 2f, getHeight() / 2f);
        canvas.scale(scale, scale);
        paint.setColor(getContext().getColor(listening ? R.color.whisper : R.color.ink));
        boolean moving = listening && ValueAnimator.areAnimatorsEnabled();
        for (int i = -6; i <= 6; i++) {
            float x = i / 6f;
            float arch = (float) Math.pow(1 - x * x * 0.93, 0.8);
            float motion = moving ? (float) (0.86 + 0.10 * Math.sin(phase - i * 0.75)
                    + 0.08 * Math.sin(phase * 1.5 + i * 1.4)) : 0.87f;
            float voice = moving ? meter : 0.65f;
            float h = processing ? 4 : 3.4f + 2.2f * arch + 36 * voice * motion * arch;
            float w = processing ? 3.1f : Math.min(h, 3.2f + arch * 0.85f + voice * 1.25f);
            float center = i * 7.2f;
            canvas.drawRoundRect(center - w / 2, -h / 2, center + w / 2, h / 2, w / 2, w / 2, paint);
        }
    }
}

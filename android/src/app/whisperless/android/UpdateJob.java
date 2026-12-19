package app.whisperless.android;

import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;
import android.net.Network;
import android.os.Handler;
import android.os.Looper;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;

/** Android decides when conditions allow the check. Re-register when the app starts after a reboot. */
public final class UpdateJob extends JobService {
    private static final int ID = 411;
    private JobParameters running;
    private Future<?> work;

    static void schedule(Context app, boolean enabled) {
        boolean scheduled = false;
        try {
            JobScheduler jobs = app.getSystemService(JobScheduler.class);
            if (!enabled) jobs.cancel(ID);
            else {
                scheduled = jobs.getPendingJob(ID) != null || jobs.schedule(
                        new JobInfo.Builder(ID, new ComponentName(app, UpdateJob.class))
                                .setPeriodic(TimeUnit.HOURS.toMillis(12))
                                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                                .setRequiresBatteryNotLow(true).build()) == JobScheduler.RESULT_SUCCESS;
            }
        } catch (RuntimeException unavailable) {
            // A system restriction on jobs must not disable startup or explicit checks.
        }
        new Updates(app).prefs.edit().putBoolean("scheduled", scheduled).apply();
    }

    @Override public boolean onStartJob(JobParameters params) {
        Network network = params.getNetwork();
        if (network == null) return false;
        running = params;
        work = Updates.WORKER.submit(() -> {
            try {
                new Updates(this).check(network::openConnection, false);
            } finally {
                new Handler(Looper.getMainLooper()).post(() -> {
                    if (running == params) {
                        running = null;
                        jobFinished(params, false);
                    }
                });
            }
        });
        return true;
    }

    @Override public boolean onStopJob(JobParameters params) {
        running = null;
        if (work != null) work.cancel(true);
        return false;
    }
}

package io.github.t3ns4ki.schoolhub;

import java.io.Closeable;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Executor;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.SynchronousQueue;
import java.util.concurrent.ThreadFactory;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/** Untrusted SAF providers cannot occupy the database/keystore worker forever.
 * One provider job and one close worker are the hard resource limit. A provider
 * ignoring cancellation may retain that slot until process exit, but cannot
 * retain UI callbacks, commit late files, or prevent local data/secret cleanup.
 */
final class DocumentJobs implements AutoCloseable {
    interface Work { Object run(Token token) throws Exception; }
    interface Commit { void run() throws Exception; }
    interface Callback { void success(Object value); void failed(boolean busy); }
    static final class Token {
        private boolean cancelled;
        private final List<Closeable> streams = new ArrayList<>();
        private final List<Runnable> cleanup = new ArrayList<>();
        synchronized void check() throws IOException { if (cancelled) throw new IOException("Document operation cancelled"); }
        synchronized void attach(Closeable stream) throws IOException { check(); streams.add(stream); }
        synchronized void onCancel(Runnable action) throws IOException { check(); cleanup.add(action); }
        synchronized void commit(Commit action) throws Exception { check(); action.run(); }
        synchronized void invalidate() { cancelled = true; }
        void clean() {
            List<Runnable> actions; List<Closeable> resources;
            synchronized (this) { actions = new ArrayList<>(cleanup); resources = new ArrayList<>(streams); }
            // Unlink private partial copies before closing a potentially hostile
            // provider descriptor. Never let a blocking close delay the UI.
            for (Runnable action : actions) { try { action.run(); } catch (RuntimeException ignored) { } }
            for (Closeable resource : resources) { try { resource.close(); } catch (Exception ignored) { } }
        }
    }
    private static ThreadFactory threads(String name) {
        return action -> { Thread thread = new Thread(action, name); thread.setDaemon(true); return thread; };
    }
    private final ThreadPoolExecutor provider = new ThreadPoolExecutor(1, 1, 0, TimeUnit.SECONDS, new SynchronousQueue<>(), threads("SchoolHub-document"));
    private final ThreadPoolExecutor closer = new ThreadPoolExecutor(1, 1, 0, TimeUnit.SECONDS, new SynchronousQueue<>(), threads("SchoolHub-document-close"));
    private final ScheduledExecutorService deadlines = Executors.newSingleThreadScheduledExecutor(threads("SchoolHub-document-deadline"));
    private final Executor callbackExecutor;
    private final long timeoutMillis;
    private final AtomicReference<Job> active = new AtomicReference<>();
    DocumentJobs(Executor callbackExecutor, long timeoutMillis) { this.callbackExecutor = callbackExecutor; this.timeoutMillis = timeoutMillis; }
    private final class Job {
        final Token token = new Token(); final AtomicBoolean finished = new AtomicBoolean();
        final Callback callback; volatile Future<?> future; volatile ScheduledFuture<?> deadline;
        Job(Callback callback) { this.callback = callback; }
        void cancel() {
            if (!finished.compareAndSet(false, true)) return;
            token.invalidate();
            callbackExecutor.execute(() -> callback.failed(false));
            if (future != null) future.cancel(true);
            try { closer.execute(token::clean); } catch (RejectedExecutionException ignored) { /* At most one blocking provider close is retained. */ }
        }
    }
    void submit(Work work, Callback callback) {
        Job job = new Job(callback);
        if (!active.compareAndSet(null, job)) { callbackExecutor.execute(() -> callback.failed(true)); return; }
        try {
            job.future = provider.submit(() -> {
                try {
                    Object value = work.run(job.token);
                    if (job.finished.compareAndSet(false, true)) callbackExecutor.execute(() -> callback.success(value));
                } catch (Exception ignored) {
                    if (job.finished.compareAndSet(false, true)) {
                        job.token.invalidate();
                        callbackExecutor.execute(() -> callback.failed(false));
                        try { closer.execute(job.token::clean); } catch (RejectedExecutionException ignoredClose) { }
                    }
                } finally {
                    if (job.deadline != null) job.deadline.cancel(false);
                    active.compareAndSet(job, null);
                }
            });
            job.deadline = deadlines.schedule(job::cancel, timeoutMillis, TimeUnit.MILLISECONDS);
            if (job.finished.get()) job.deadline.cancel(false);
        } catch (RejectedExecutionException ignored) {
            active.compareAndSet(job, null);
            callbackExecutor.execute(() -> callback.failed(true));
        }
    }
    void cancelActive() { Job job = active.get(); if (job != null) job.cancel(); }
    @Override public void close() {
        cancelActive(); provider.shutdownNow(); closer.shutdownNow(); deadlines.shutdownNow();
    }
}

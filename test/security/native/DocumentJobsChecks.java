package io.github.t3ns4ki.schoolhub;

import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

/** No Android runtime, network, accounts or user files are used. */
public final class DocumentJobsChecks {
    private static void check(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }
    public static void main(String[] args) throws Exception {
        CountDownLatch entered = new CountDownLatch(1), release = new CountDownLatch(1), timeout = new CountDownLatch(1);
        AtomicInteger callbacks = new AtomicInteger(), commits = new AtomicInteger(), busy = new AtomicInteger();
        try (DocumentJobs jobs = new DocumentJobs(Runnable::run, 100)) {
            jobs.submit(token -> {
                entered.countDown();
                while (release.getCount() != 0) {
                    try { release.await(); } catch (InterruptedException deliberatelyUncooperativeProvider) { }
                }
                token.commit(commits::incrementAndGet);
                return null;
            }, new DocumentJobs.Callback() {
                public void success(Object value) { callbacks.incrementAndGet(); }
                public void failed(boolean rejected) { callbacks.incrementAndGet(); timeout.countDown(); }
            });
            check(entered.await(2, TimeUnit.SECONDS), "provider starts");
            check(timeout.await(2, TimeUnit.SECONDS), "uncooperative provider has a bounded callback deadline");
            jobs.submit(token -> null, new DocumentJobs.Callback() {
                public void success(Object value) { throw new AssertionError("second provider must not run"); }
                public void failed(boolean rejected) { if (rejected) busy.incrementAndGet(); }
            });
            check(busy.get() == 1, "no unbounded queue or replacement worker threads");
            release.countDown();
        }
        Thread.sleep(100);
        check(callbacks.get() == 1 && commits.get() == 0, "cancelled operation cannot commit late or callback twice");
        System.out.println("DocumentJobs cancellation, callback deadline, late-commit and worker-bound checks passed");
    }
}

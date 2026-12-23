public with sharing class KwtSMSBulkSendQueueable implements Queueable, Database.AllowsCallouts {

    // One API request: up to 200 numbers that get the same text
    public class Batch {
        private List<String> phones;
        private String message;
        private String senderId;

        public Batch(List<String> phones, String message, String senderId) {
            this.phones = phones;
            this.message = message;
            this.senderId = senderId;
        }
    }

    @TestVisible
    private static Integer requestsPerJob = 50;
    // A request without an answer logs one row per number: stay well inside the DML row limit
    @TestVisible
    private static Integer maxLogRows = 2000;

    private List<Batch> batches;
    private Integer perJob;

    public KwtSMSBulkSendQueueable(List<Batch> batches) {
        this.batches = batches;
        this.perJob = requestsPerJob;
    }

    public void execute(QueueableContext context) {
        KwtSMSEngine.startJob();
        requestsPerJob = perJob;    // the next job in the chain keeps the same size

        // Each batch is tried once. One with an unknown outcome is logged, never resent.
        Integer done = 0;
        while (done < batches.size() && done < perJob && KwtSMSLogger.getBufferSize() < maxLogRows) {
            Batch b = batches[done];
            done++;
            try {
                KwtSMSEngine.sendDeferred(b.phones, b.message, b.senderId);
            } catch (Exception e) {
                KwtSMSLogger.logError('SMS_SEND', 'Exception: ' + e.getMessage());
            }
        }

        List<Batch> remaining = new List<Batch>();
        for (Integer i = done; i < batches.size(); i++) {
            remaining.add(batches[i]);
        }
        KwtSMSEngine.carryOver(remaining);
        // commitPending enqueues the next job with everything still waiting
        KwtSMSEngine.commitPending();
    }
}

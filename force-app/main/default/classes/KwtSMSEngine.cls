public with sharing class KwtSMSEngine {

    public class SendResult {
        @AuraEnabled public String status;       // 'Sent', 'Failed', 'Skipped'
        @AuraEnabled public String msgId;
        @AuraEnabled public Integer numbersProcessed;
        @AuraEnabled public String errorCode;
        @AuraEnabled public String errorMessage;
        @AuraEnabled public Decimal balanceAfter;
        public Boolean queued = false;    // true: a queueable job sends it
    }

    // Writes collected during the transaction. DML before a callout throws "uncommitted
    // work pending", so nothing is written until commitPending().
    private static Decimal pendingBalance;
    private static Boolean pendingZeroCheck = false;
    // Last clear answer about the saved login: true = refused, false = accepted, null = none
    private static Boolean pendingLoginRefused;
    private static Boolean hasWritten = false;
    private static List<KwtSMSBulkSendQueueable.Batch> pendingBatches =
        new List<KwtSMSBulkSendQueueable.Batch>();
    private static Boolean inBulkJob = false;
    // Read once per transaction: one query per record would pass the 100-query limit
    private static List<String> cachedCoverage;
    private static Boolean zeroCheckLookedUp = false;

    private static final Integer MAX_NUMBERS_PER_REQUEST = 200;
    private static final String QUEUED_MESSAGE = 'Queued for bulk processing';
    // Stay under the 100 callouts and 120 seconds of callout time Apex allows per transaction
    private static final Integer MAX_CALLOUT_MS = 60000;
    private static final Long STARTED_AT = System.currentTimeMillis();
    @TestVisible
    private static Integer maxDirectCallouts = 90;

    /**
     * Main entry point for a single SMS send.
     * Follows the 13-step pipeline from the spec.
     * To send several times in one transaction, call sendDeferred() for each and then
     * commitPending() once.
     */
    public static SendResult send(List<String> phones, String message, String senderId) {
        SendResult result = sendDeferred(phones, message, senderId);
        if (!commitPending() && result.queued) {
            result.status = 'Failed';
            result.errorMessage = 'Not sent: the bulk job could not be queued';
        }
        return result;
    }

    /**
     * Same pipeline, without any DML. The caller must call commitPending() afterwards.
     */
    public static SendResult sendDeferred(List<String> phones, String message, String senderId) {
        SendResult result = new SendResult();
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();

        // Guard 1: Gateway enabled?
        if (!config.Gateway_Enabled__c) {
            result.status = 'Skipped';
            result.errorMessage = 'Gateway is disabled';
            KwtSMSLogger.logInfo('GUARD', 'Gateway disabled, SMS skipped');
            return result;
        }

        // Guard 2: Gateway connected?
        if (!config.Gateway_Connected__c) {
            result.status = 'Failed';
            result.errorMessage = 'Gateway is not configured';
            KwtSMSLogger.logError('GUARD', 'Gateway not connected');
            return result;
        }

        // Guard 3: Balance > 0? A zero saved balance is checked with the API first (at most
        // once every 15 minutes), so a top-up works before the daily sync.
        Decimal balance = pendingBalance != null ? pendingBalance : config.Cached_Balance__c;
        if (balance == null || balance <= 0) {
            if (!zeroCheckLookedUp && canCallOut()) {
                zeroCheckLookedUp = true;
                if (zeroBalanceCheckDue(KwtSMSSettingsService.getZeroBalanceCheckedAt(), Datetime.now())) {
                    pendingZeroCheck = true;
                    balance = fetchBalance();
                    pendingBalance = balance;
                }
            }
            if (balance == null || balance <= 0) {
                result.status = 'Failed';
                result.errorMessage = 'Insufficient balance';
                KwtSMSLogger.logError('GUARD', 'Zero balance, SMS not sent');
                return result;
            }
        }

        // Step 4: Normalize phones
        if (cachedCoverage == null) {
            cachedCoverage = KwtSMSSettingsService.getCoverage();
        }
        List<String> coverage = cachedCoverage;
        List<String> normalizedPhones = new List<String>();
        for (String phone : phones) {
            if (String.isNotBlank(phone)) {
                normalizedPhones.add(KwtSMSPhoneUtils.normalize(phone, coverage, config.Default_Country_Code__c));
            }
        }

        // Step 5: Verify phones
        List<String> validPhones = new List<String>();
        for (String phone : normalizedPhones) {
            if (KwtSMSPhoneUtils.verify(phone)) {
                validPhones.add(phone);
            } else {
                KwtSMSLogger.logDebug('VERIFY', 'Invalid phone skipped: ' + phone.left(6) + '***');
            }
        }

        // Step 6: Deduplicate
        validPhones = KwtSMSPhoneUtils.deduplicate(validPhones);

        // Step 7: Check coverage
        Map<String, List<String>> coverageResult = KwtSMSPhoneUtils.checkCoverage(validPhones, coverage);
        validPhones = coverageResult.get('covered');
        List<String> uncoveredPhones = coverageResult.get('uncovered');
        if (uncoveredPhones != null && !uncoveredPhones.isEmpty()) {
            KwtSMSLogger.logDebug('COVERAGE', uncoveredPhones.size() + ' numbers skipped (no coverage)');
        }

        // Guard 8: Any valid phones left?
        if (validPhones == null || validPhones.isEmpty()) {
            result.status = 'Failed';
            result.errorMessage = 'No valid phone numbers';
            KwtSMSLogger.logError('VALIDATE', 'No valid phones after normalization/verification');
            return result;
        }

        // Step 9: Clean message
        message = KwtSMSMessageUtils.cleanMessage(message);

        // Step 10: Validate length
        if (!KwtSMSMessageUtils.validateLength(message)) {
            result.status = 'Failed';
            result.errorMessage = 'Message too long (more than 7 SMS parts)';
            KwtSMSLogger.logError('VALIDATE', 'Message has more than 7 SMS parts');
            return result;
        }

        // Step 11: Send
        // Use provided sender ID or default from config
        String activeSender = String.isNotBlank(senderId) ? senderId : config.Sender_ID__c;
        Map<String, String> creds = KwtSMSSettingsService.getCredentials();
        String username = creds.get('username');
        String password = creds.get('password');

        if (validPhones.size() <= MAX_NUMBERS_PER_REQUEST && canCallOut()) {
            // Single batch
            String mobile = String.join(validPhones, ',');
            try {
                KwtSMSClient.SendResponse response = KwtSMSClient.send(
                    mobile, message, activeSender, username, password, config.Test_Mode__c);

                noteLogin(response.result, response.errorCode);

                // Step 12: Process response
                if (response.result == 'OK') {
                    result.status = 'Sent';
                    result.msgId = response.msgId;
                    result.numbersProcessed = response.numbers;
                    result.balanceAfter = response.balanceAfter;
                    // Update cached balance (saved by commitPending)
                    pendingBalance = response.balanceAfter;
                    // Log success
                    KwtSMSLogger.logSend(
                        mobile.left(20), message, 'Sent', null, null,
                        'SMS_SEND', response.msgId, response.pointsCharged,
                        response.balanceAfter, null, null,
                        activeSender, config.Test_Mode__c, null);
                } else {
                    result.status = 'Failed';
                    result.errorCode = response.errorCode;
                    result.errorMessage = response.errorDescription;
                    // One row per number, so no refused number is lost
                    for (String phone : validPhones) {
                        KwtSMSLogger.logSend(
                            phone, message, 'Failed',
                            response.errorCode, response.errorDescription,
                            'SMS_SEND', null, 0, null, null, null,
                            activeSender, config.Test_Mode__c, null);
                    }
                }
            } catch (Exception e) {
                result.status = 'Failed';
                result.errorMessage = e.getMessage();
                // No answer does not mean not sent: keep each number so it can be checked
                for (String phone : validPhones) {
                    KwtSMSLogger.logSend(
                        phone, message, 'Unconfirmed',
                        null, 'No confirmation from kwtSMS: ' + e.getMessage(),
                        'SMS_SEND', null, null, null, null, null,
                        activeSender, config.Test_Mode__c, null);
                }
            }
        } else {
            // Too many numbers for one request, or no callout possible any more in this
            // transaction: a queueable job sends it (commitPending enqueues the job).
            queue(validPhones, message, activeSender, result);
        }

        // Step 13: Return (logs are flushed by commitPending)
        return result;
    }

    /**
     * Enqueue the queued sends and write what the sends of this transaction collected:
     * balance, check time and logs. Returns false if the queued sends could not be enqueued.
     * A failed write is not thrown: messages already sent must not look unsent.
     */
    public static Boolean commitPending() {
        Boolean enqueued = true;
        if (!pendingBatches.isEmpty()) {
            enqueued = enqueuePending();
        }
        try {
            if (pendingZeroCheck) {
                KwtSMSSettingsService.setZeroBalanceCheckedAt(Datetime.now());
                pendingZeroCheck = false;
                hasWritten = true;
            }
            if (pendingBalance != null) {
                KwtSMSSettingsService.updateBalance(pendingBalance);
                pendingBalance = null;
                hasWritten = true;
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'kwtSMS: could not save the balance: ' + e.getMessage());
        }
        // Separate, so one failed write never loses the others
        try {
            if (KwtSMSSettingsService.setLoginRefused(pendingLoginRefused)) {
                hasWritten = true;
            }
            pendingLoginRefused = null;
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'kwtSMS: could not save the login state: ' + e.getMessage());
        }
        try {
            if (KwtSMSLogger.flush()) {
                hasWritten = true;
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, 'kwtSMS: could not save the send log: ' + e.getMessage());
        }
        return enqueued;
    }

    /**
     * Called first by the bulk job: a new job has written nothing yet.
     */
    public static void startJob() {
        hasWritten = false;
        inBulkJob = true;
    }

    /**
     * Add requests the current bulk job did not get to.
     */
    public static void carryOver(List<KwtSMSBulkSendQueueable.Batch> batches) {
        pendingBatches.addAll(batches);
    }

    // A callout is possible only before the first write and within the callout limits
    private static Boolean canCallOut() {
        return !hasWritten
            && Limits.getCallouts() < maxDirectCallouts
            && System.currentTimeMillis() - STARTED_AT < MAX_CALLOUT_MS;
    }

    private static void queue(List<String> phones, String message, String senderId, SendResult result) {
        if (pendingBatches.isEmpty() && Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs()) {
            result.status = 'Failed';
            result.errorMessage = 'Not sent: no queueable job left in this transaction';
            KwtSMSLogger.logError('SMS_SEND', result.errorMessage);
            return;
        }
        List<String> part = new List<String>();
        for (String phone : phones) {
            part.add(phone);
            if (part.size() == MAX_NUMBERS_PER_REQUEST) {
                pendingBatches.add(new KwtSMSBulkSendQueueable.Batch(part, message, senderId));
                part = new List<String>();
            }
        }
        if (!part.isEmpty()) {
            pendingBatches.add(new KwtSMSBulkSendQueueable.Batch(part, message, senderId));
        }
        result.queued = true;
        result.status = 'Sent';    // callers read 'Sent' as accepted
        result.errorMessage = QUEUED_MESSAGE;
        KwtSMSLogger.logInfo('SMS_SEND', 'Bulk send queued: ' + phones.size() + ' numbers');
    }

    private static Boolean enqueuePending() {
        List<KwtSMSBulkSendQueueable.Batch> batches = pendingBatches;
        pendingBatches = new List<KwtSMSBulkSendQueueable.Batch>();
        try {
            KwtSMSBulkSendQueueable job = new KwtSMSBulkSendQueueable(batches);
            if (inBulkJob) {
                System.enqueueJob(job);    // the chain keeps the depth set by its first job
            } else {
                // Developer and Trial orgs stop a chain at 5 jobs unless a depth is set
                AsyncOptions options = new AsyncOptions();
                options.MaximumQueueableStackDepth = batches.size() + 1;
                System.enqueueJob(job, options);
            }
            hasWritten = true;
            return true;
        } catch (Exception e) {
            KwtSMSLogger.logError('SMS_SEND', 'Queued numbers NOT sent, job not enqueued: ' + e.getMessage());
            return false;
        }
    }

    /**
     * True when no zero-balance check ran in the last 15 minutes.
     */
    @TestVisible
    private static Boolean zeroBalanceCheckDue(Datetime lastCheck, Datetime now) {
        return lastCheck == null || lastCheck.addMinutes(15) <= now;
    }

    private static void noteLogin(String apiResult, String errorCode) {
        Boolean refused = KwtSMSClient.loginRefused(apiResult, errorCode);
        if (refused != null) {
            pendingLoginRefused = refused;
        }
    }

    /**
     * Balance from the API, or null when the call fails. Makes a callout, no DML.
     */
    private static Decimal fetchBalance() {
        try {
            Map<String, String> creds = KwtSMSSettingsService.getCredentials();
            KwtSMSClient.BalanceResponse balance = KwtSMSClient.getBalance(
                creds.get('username'), creds.get('password'));
            noteLogin(balance.result, balance.errorCode);
            return balance.result == 'OK' ? balance.available : null;
        } catch (Exception e) {
            KwtSMSLogger.logError('GUARD', 'Balance check failed: ' + e.getMessage());
            return null;
        }
    }
}

@IsTest
private class KwtSMSSyncJobTest {

    /**
     * Multi-endpoint mock: returns appropriate JSON based on the request URL.
     */
    private class SyncMultiMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setHeader('Content-Type', 'application/json');

            String endpoint = req.getEndpoint();
            if (endpoint.contains('balance/')) {
                res.setBody('{"result":"OK","available":150,"purchased":1000}');
            } else if (endpoint.contains('senderid/')) {
                res.setBody('{"result":"OK","senderid":["KWT-SMS","MYAPP"]}');
            } else if (endpoint.contains('coverage/')) {
                res.setBody('{"result":"OK","coverage":["965","966","971","20","44"]}');
            } else {
                res.setBody('{"result":"OK"}');
            }
            return res;
        }
    }

    @TestSetup
    static void makeData() {
        // 2026-11-26 15:12 +03: give the test user FLS via the KwtSMS_Admin permission set. Job 132.
        KwtSMSTestUtils.grantAdminAccess();
        KwtSMS_Config__c config = new KwtSMS_Config__c();
        config.Gateway_Connected__c = true;
        config.Cached_Balance__c = 100;
        upsert config;
    }

    @IsTest
    static void testExecute_enqueuesQueueable() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, new SyncMultiMock());

        KwtSMS_Config__c config = KwtSMS_Config__c.getOrgDefaults();
        config.Gateway_Connected__c = true;
        upsert config;

        Test.startTest();
        KwtSMSSyncJob job = new KwtSMSSyncJob();
        job.execute(null);
        Test.stopTest();

        // After stopTest, async jobs (Queueable) have run.
        // Verify the sync result: Last_Sync__c should be set.
        // 2026-11-26 14:58 +03: restored declaration dropped by my cache edit. Job 132.
        KwtSMS_Config__c updated = KwtSMS_Config__c.getOrgDefaults();
        System.assertNotEquals(null, updated.Last_Sync__c,
            'Last_Sync__c should be set after Queueable runs');
        }
    }

    @IsTest
    static void testExecute_skipsWhenNotConnected() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMS_Config__c config = KwtSMS_Config__c.getOrgDefaults();
        config.Gateway_Connected__c = false;
        upsert config;

        Test.startTest();
        KwtSMSSyncJob job = new KwtSMSSyncJob();
        job.execute(null);
        Test.stopTest();

        // Last_Sync__c should remain null since we skipped.
        // 2026-11-26 14:58 +03: restored declaration dropped by my cache edit. Job 132.
        KwtSMS_Config__c updated = KwtSMS_Config__c.getOrgDefaults();
        System.assertEquals(null, updated.Last_Sync__c,
            'Last_Sync__c should not be set when gateway is not connected');
        }
    }

    @IsTest
    static void testSyncQueueable_updatesBalance() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, new SyncMultiMock());

        Test.startTest();
        System.enqueueJob(new KwtSMSSyncQueueable());
        Test.stopTest();

        // 2026-11-26 14:58 +03: restored declaration dropped by my cache edit. Job 132.
        KwtSMS_Config__c updated = KwtSMS_Config__c.getOrgDefaults();
        System.assertEquals(150, updated.Cached_Balance__c,
            'Cached balance should be updated to 150');
        }
    }

    @IsTest
    static void testSyncQueueable_updatesSenderIds() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, new SyncMultiMock());

        Test.startTest();
        System.enqueueJob(new KwtSMSSyncQueueable());
        Test.stopTest();

        // 2026-11-26 14:50 +03: caches now live in KwtSMS_Cache__c, read via settings service; assertions unchanged in meaning. Job 132.
        List<String> ids = KwtSMSSettingsService.getSenderIds();
        System.assert(ids.contains('KWT-SMS'), 'KWT-SMS should be in sender IDs');
        System.assert(ids.contains('MYAPP'), 'MYAPP should be in sender IDs');
        }
    }

    @IsTest
    static void testSyncQueueable_updatesLastSync() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, new SyncMultiMock());

        // 2026-11-26 16:30 +03: Datetime fields store whole seconds, so compare against the start time truncated to the second (test bug, assertion intent unchanged). Job 132.
        Datetime nowTs = Datetime.now();
        Datetime beforeSync = Datetime.newInstance(nowTs.date(), Time.newInstance(nowTs.hour(), nowTs.minute(), nowTs.second(), 0));

        Test.startTest();
        System.enqueueJob(new KwtSMSSyncQueueable());
        Test.stopTest();

        // 2026-11-26 14:58 +03: restored declaration dropped by my cache edit. Job 132.
        KwtSMS_Config__c updated = KwtSMS_Config__c.getOrgDefaults();
        System.assertNotEquals(null, updated.Last_Sync__c,
            'Last_Sync__c should be set after sync');
        System.assert(updated.Last_Sync__c >= beforeSync,
            'Last_Sync__c should be at or after the sync start time');
        }
    }

    @IsTest
    static void testSchedule_returnsJobId() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.startTest();
        Id jobId = KwtSMSSyncJob.schedule();
        Test.stopTest();

        System.assertNotEquals(null, jobId,
            'schedule() should return a non-null job ID');

        // Clean up the scheduled job
        List<CronTrigger> jobs = [
            SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = :KwtSMSSyncJob.JOB_NAME
        ];
        if (!jobs.isEmpty()) {
            System.abortJob(jobs[0].Id);
        }
        }
    }
}

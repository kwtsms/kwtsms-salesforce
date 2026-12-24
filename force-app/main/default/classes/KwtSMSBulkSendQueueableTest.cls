@IsTest
private class KwtSMSBulkSendQueueableTest {

    @TestSetup
    static void setup() {
        // give the test user FLS via the KwtSMS_Admin permission set.
        KwtSMSTestUtils.grantAdminAccess();
        KwtSMS_Config__c config = new KwtSMS_Config__c();
        config.Gateway_Enabled__c = true;
        config.Gateway_Connected__c = true;
        config.Cached_Balance__c = 1000;
        config.Sender_ID__c = 'KWT-SMS';
        config.Test_Mode__c = true;
        config.Debug_Logging__c = true;
        config.Default_Language__c = 'en';
        config.Default_Country_Code__c = '965';
        // 999 joins the coverage fixture for the synthetic 999 range below
        // caches moved from KwtSMS_Config__c to KwtSMS_Cache__c, set via settings service.
        // cache write needs the refreshed FLS, so run it inside runAs(self).
        System.runAs(new User(Id = UserInfo.getUserId())) { KwtSMSSettingsService.setCoverage(new List<String>{ '965', '966', '971', '999' }); }
        // caches moved from KwtSMS_Config__c to KwtSMS_Cache__c, set via settings service.
        // cache write needs the refreshed FLS, so run it inside runAs(self).
        System.runAs(new User(Id = UserInfo.getUserId())) { KwtSMSSettingsService.setSenderIds(new List<String>{ 'KWT-SMS' }); }
        insert config;
    }

    // Build a list of valid phone numbers of a given size
    // was a generated Kuwait mobile-shaped range (real people); now 9991234xxxx,
    // 11 digits in unassigned country code 999, which passes verify() and the coverage fixture
    private static List<String> buildPhones(Integer count) {
        List<String> phones = new List<String>();
        for (Integer i = 0; i < count; i++) {
            // Vary last 4 digits under the unassigned 999 country code (9991234xxxx)
            phones.add('9991234' + String.valueOf(1000 + i));
        }
        return phones;
    }

    // Charges one credit per number, so the log shows how many numbers each request carried
    private class PerNumberMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(req.getBody());
            Integer count = ((String) body.get('mobile')).split(',').size();
            System.assert(count <= 200, 'At most 200 numbers per request');
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"result":"OK","msg-id":"abc123def456","numbers":' + count
                + ',"points-charged":' + count + ',"balance-after":500}');
            return res;
        }
    }

    private static void sendAndAssert(Integer count, Integer expectedRequests) {
        Test.setMock(HttpCalloutMock.class, new PerNumberMock());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(buildPhones(count), 'Hello all', null);
        Test.stopTest();

        System.assertEquals(true, result.queued);
        List<SMS_Log__c> sent = [SELECT Points_Charged__c FROM SMS_Log__c WHERE Message_ID__c != null];
        System.assertEquals(expectedRequests, sent.size());
        Decimal numbers = 0;
        for (SMS_Log__c log : sent) {
            numbers += log.Points_Charged__c;
        }
        System.assertEquals(count, numbers.intValue(), 'Every number was sent');
    }

    @IsTest
    static void testSend_201numbers() {
        System.runAs(new User(Id = UserInfo.getUserId())) { sendAndAssert(201, 2); }
    }

    @IsTest
    static void testSend_451numbers() {
        System.runAs(new User(Id = UserInfo.getUserId())) { sendAndAssert(451, 3); }
    }

    @IsTest
    static void testSend_1000numbers() {
        System.runAs(new User(Id = UserInfo.getUserId())) { sendAndAssert(1000, 5); }
    }

    // One request per job: five chained jobs, more than the default depth of a Developer org
    @IsTest
    static void testSend_chain_carriesEverything() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMSBulkSendQueueable.requestsPerJob = 1;
        sendAndAssert(1000, 5);
        }
    }

    // A timeout leaves the outcome unknown: the batch is logged and not tried again
    @IsTest
    static void testExecute_unknownOutcome_notResent() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, new TimeoutMock());

        Test.startTest();
        System.enqueueJob(new KwtSMSBulkSendQueueable(new List<KwtSMSBulkSendQueueable.Batch>{
            new KwtSMSBulkSendQueueable.Batch(buildPhones(3), 'Hello', 'KWT-SMS') }));
        Test.stopTest();

        // One row per number, with its text; a retry would log them a second time
        List<SMS_Log__c> rows = [SELECT Phone__c, Message__c FROM SMS_Log__c WHERE Status__c = 'Unconfirmed'];
        System.assertEquals(3, rows.size());
        Set<String> phones = new Set<String>();
        for (SMS_Log__c row : rows) {
            phones.add(row.Phone__c);
            System.assertEquals('Hello', row.Message__c);
        }
        System.assertEquals(new Set<String>(buildPhones(3)), phones);
        }
    }

    // Many unanswered requests: the job stops early and hands the rest to the next one
    @IsTest
    static void testExecute_logRowLimit_carriesOver() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, new TimeoutMock());
        KwtSMSBulkSendQueueable.maxLogRows = 3;
        List<KwtSMSBulkSendQueueable.Batch> batches = new List<KwtSMSBulkSendQueueable.Batch>{
            new KwtSMSBulkSendQueueable.Batch(buildPhones(3), 'One', 'KWT-SMS'),
            new KwtSMSBulkSendQueueable.Batch(buildPhones(3), 'Two', 'KWT-SMS') };

        Test.startTest();
        new KwtSMSBulkSendQueueable(batches).execute(null);
        System.assertEquals(3, [SELECT COUNT() FROM SMS_Log__c WHERE Status__c = 'Unconfirmed']);
        System.assertEquals(1, Limits.getQueueableJobs());
        Test.stopTest();
        }
    }

    private class TimeoutMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            CalloutException e = new CalloutException();
            e.setMessage('Read timed out');
            throw e;
        }
    }
}

@IsTest
private class KwtSMSSendActionTest {

    @TestSetup
    static void setup() {
        // 2026-11-26 15:12 +03: give the test user FLS via the KwtSMS_Admin permission set. Job 132.
        KwtSMSTestUtils.grantAdminAccess();
        KwtSMS_Config__c config = new KwtSMS_Config__c();
        config.Gateway_Enabled__c = true;
        config.Gateway_Connected__c = true;
        config.Cached_Balance__c = 100;
        config.Sender_ID__c = 'KWT-SMS';
        config.Test_Mode__c = true;
        config.Debug_Logging__c = true;
        config.Default_Language__c = 'en';
        config.Default_Country_Code__c = '965';
        // 2026-11-05 10:08 +03: test number is now 99912345678 (country code 999 is unassigned), so 999 joins the coverage fixture; replaces a real person's number, int-testnumber
        // 2026-11-26 14:45 +03: caches moved from KwtSMS_Config__c to KwtSMS_Cache__c, set via settings service. Job 132.
        // 2026-11-26 16:10 +03: cache write needs the refreshed FLS, so run it inside runAs(self). Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) { KwtSMSSettingsService.setCoverage(new List<String>{ '965', '966', '971', '999' }); }
        // 2026-11-26 14:45 +03: caches moved from KwtSMS_Config__c to KwtSMS_Cache__c, set via settings service. Job 132.
        // 2026-11-26 16:10 +03: cache write needs the refreshed FLS, so run it inside runAs(self). Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) { KwtSMSSettingsService.setSenderIds(new List<String>{ 'KWT-SMS' }); }
        insert config;
    }

    // Helper: update config fields on the org-defaults record
    private static void updateConfig(Map<String, Object> fields) {
        KwtSMS_Config__c config = KwtSMS_Config__c.getOrgDefaults();
        for (String field : fields.keySet()) {
            config.put(field, fields.get(field));
        }
        upsert config;
    }

    // -----------------------------------------------------------------------
    // testSendSMS_singleRequest
    // -----------------------------------------------------------------------

    @IsTest
    static void testSendSMS_singleRequest() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        KwtSMSSendAction.SMSRequest req = new KwtSMSSendAction.SMSRequest();
        req.phoneNumber = '99912345678';
        req.messageBody = 'Hello from Flow';
        req.senderId = 'KWT-SMS';

        Test.startTest();
        List<KwtSMSSendAction.SMSResult> results = KwtSMSSendAction.sendSMS(
            new List<KwtSMSSendAction.SMSRequest>{ req }
        );
        Test.stopTest();

        System.assertEquals(1, results.size(), 'Expected exactly 1 result');
        System.assertEquals(true, results[0].success, 'Expected success=true for valid send');
        System.assertNotEquals(null, results[0].messageId, 'Expected messageId to be populated');
        System.assertEquals('abc123def456', results[0].messageId, 'Expected msgId from mock');
        }
    }

    // -----------------------------------------------------------------------
    // testSendSMS_multipleRequests
    // -----------------------------------------------------------------------

    @IsTest
    static void testSendSMS_multipleRequests() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        KwtSMSSendAction.SMSRequest req1 = new KwtSMSSendAction.SMSRequest();
        req1.phoneNumber = '99912345678';
        req1.messageBody = 'Message 1';

        KwtSMSSendAction.SMSRequest req2 = new KwtSMSSendAction.SMSRequest();
        req2.phoneNumber = '96658765432';
        req2.messageBody = 'Message 2';

        KwtSMSSendAction.SMSRequest req3 = new KwtSMSSendAction.SMSRequest();
        req3.phoneNumber = '97158765432';
        req3.messageBody = 'Message 3';

        Test.startTest();
        List<KwtSMSSendAction.SMSResult> results = KwtSMSSendAction.sendSMS(
            new List<KwtSMSSendAction.SMSRequest>{ req1, req2, req3 }
        );
        Test.stopTest();

        System.assertEquals(3, results.size(), 'Expected 3 results for 3 requests');
        }
    }

    // -----------------------------------------------------------------------
    // testSendSMS_returnsOutputVariables
    // -----------------------------------------------------------------------

    @IsTest
    static void testSendSMS_returnsOutputVariables() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        KwtSMSSendAction.SMSRequest req = new KwtSMSSendAction.SMSRequest();
        req.phoneNumber = '99912345678';
        req.messageBody = 'Test output variables';
        req.senderId = null;

        Test.startTest();
        List<KwtSMSSendAction.SMSResult> results = KwtSMSSendAction.sendSMS(
            new List<KwtSMSSendAction.SMSRequest>{ req }
        );
        Test.stopTest();

        System.assertEquals(1, results.size(), 'Expected 1 result');
        KwtSMSSendAction.SMSResult result = results[0];

        // All three output variables must be set
        System.assertNotEquals(null, result.success, 'success field must be populated');
        System.assertEquals(true, result.success, 'Expected success=true on mock success');
        System.assertNotEquals(null, result.messageId, 'messageId field must be populated');
        System.assertEquals('abc123def456', result.messageId, 'Expected messageId from mock');
        // errorMessage is null on success - verify the field exists by checking it is accessible
        // (a null errorMessage on success is correct behaviour)
        System.assertEquals(null, result.errorMessage,
            'errorMessage should be null on successful send');
        }
    }

    // -----------------------------------------------------------------------
    // testSendSMS_gatewayDisabled
    // -----------------------------------------------------------------------

    @IsTest
    static void testSendSMS_gatewayDisabled() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        updateConfig(new Map<String, Object>{ 'Gateway_Enabled__c' => false });
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        KwtSMSSendAction.SMSRequest req = new KwtSMSSendAction.SMSRequest();
        req.phoneNumber = '99912345678';
        req.messageBody = 'Should not be sent';
        req.senderId = null;

        Test.startTest();
        List<KwtSMSSendAction.SMSResult> results = KwtSMSSendAction.sendSMS(
            new List<KwtSMSSendAction.SMSRequest>{ req }
        );
        Test.stopTest();

        System.assertEquals(1, results.size(), 'Expected 1 result');
        System.assertEquals(false, results[0].success,
            'Expected success=false when gateway is disabled');
        System.assertNotEquals(null, results[0].errorMessage,
            'Expected errorMessage to be populated when gateway is disabled');
        }
    }
}

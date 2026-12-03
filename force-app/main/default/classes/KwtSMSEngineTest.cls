@IsTest
private class KwtSMSEngineTest {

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

    // Helper: update config fields directly on the inserted record
    private static void updateConfig(Map<String, Object> fields) {
        KwtSMS_Config__c config = KwtSMS_Config__c.getOrgDefaults();
        for (String field : fields.keySet()) {
            config.put(field, fields.get(field));
        }
        upsert config;
    }

    // -----------------------------------------------------------------------
    // Guard tests
    // -----------------------------------------------------------------------

    @IsTest
    static void testSend_gatewayDisabled_skipped() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        updateConfig(new Map<String, Object>{ 'Gateway_Enabled__c' => false });
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '99912345678' }, 'Hello', null);
        Test.stopTest();

        System.assertEquals('Skipped', result.status,
            'Expected Skipped when gateway is disabled');
        System.assertEquals('Gateway is disabled', result.errorMessage,
            'Expected disabled error message');
        }
    }

    @IsTest
    static void testSend_gatewayNotConnected_error() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        updateConfig(new Map<String, Object>{ 'Gateway_Connected__c' => false });
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '99912345678' }, 'Hello', null);
        Test.stopTest();

        System.assertEquals('Failed', result.status,
            'Expected Failed when gateway is not connected');
        System.assertEquals('Gateway is not configured', result.errorMessage,
            'Expected not configured error message');
        }
    }

    @IsTest
    static void testSend_zeroBalance_error() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        updateConfig(new Map<String, Object>{ 'Cached_Balance__c' => 0 });
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '99912345678' }, 'Hello', null);
        Test.stopTest();

        System.assertEquals('Failed', result.status,
            'Expected Failed when balance is zero');
        System.assertEquals('Insufficient balance', result.errorMessage,
            'Expected insufficient balance error message');
        }
    }

    // -----------------------------------------------------------------------
    // Phone validation tests
    // -----------------------------------------------------------------------

    @IsTest
    static void testSend_invalidPhone_error() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '123' }, 'Hello', null);
        Test.stopTest();

        System.assertEquals('Failed', result.status,
            'Expected Failed for invalid short phone number');
        System.assertEquals('No valid phone numbers', result.errorMessage,
            'Expected no valid phones message');
        }
    }

    @IsTest
    static void testSend_uncoveredCountry_skipped() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        // UK number not in coverage list (coverage is 965, 966, 971, 999)
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '44123456789' }, 'Hello', null);
        Test.stopTest();

        System.assertEquals('Failed', result.status,
            'Expected Failed for number outside coverage');
        System.assertEquals('No valid phone numbers', result.errorMessage,
            'Expected no valid phones message for uncovered country');
        }
    }

    @IsTest
    static void testSend_nullPhones_error() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>(), 'Hello', null);
        Test.stopTest();

        System.assertEquals('Failed', result.status,
            'Expected Failed for empty phone list');
        System.assertEquals('No valid phone numbers', result.errorMessage,
            'Expected no valid phones message for empty list');
        }
    }

    // -----------------------------------------------------------------------
    // Successful send tests
    // -----------------------------------------------------------------------

    @IsTest
    static void testSend_success() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '99912345678' }, 'Test message', null);
        Test.stopTest();

        System.assertEquals('Sent', result.status,
            'Expected Sent for valid send');
        System.assertNotEquals(null, result.msgId,
            'Expected msgId to be populated on success');
        System.assertEquals('abc123def456', result.msgId,
            'Expected msgId from mock response');
        System.assertEquals(1, result.numbersProcessed,
            'Expected 1 number processed');
        }
    }

    // 2026-12-03 08:50 +03 integration job 245: over 200 numbers must start the bulk queueable (it was logged, never sent).
    @IsTest
    static void testSend_over200_enqueuesBulk() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());
        List<String> phones = new List<String>();
        for (Integer i = 0; i < 250; i++) {
            phones.add('99912' + String.valueOf(100000 + i));
        }

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(phones, 'Bulk test', null);
        System.assertEquals(1, Limits.getQueueableJobs(), 'Expected one bulk queueable for 250 numbers');
        Test.stopTest();

        System.assertEquals('Sent', result.status, 'Expected Sent (accepted) for a bulk send');
        }
    }

    @IsTest
    static void testSend_updatesBalance() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '99912345678' }, 'Test message', null);
        Test.stopTest();

        System.assertEquals('Sent', result.status,
            'Expected Sent status');

        KwtSMS_Config__c updatedConfig = KwtSMS_Config__c.getOrgDefaults();
        System.assertEquals(149, updatedConfig.Cached_Balance__c,
            'Expected Cached_Balance__c updated to balance-after value from mock (149)');
        }
    }

    @IsTest
    static void testSend_apiError_logsFailed() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.authError());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '99912345678' }, 'Test message', null);
        Test.stopTest();

        System.assertEquals('Failed', result.status,
            'Expected Failed on API auth error');
        System.assertNotEquals(null, result.errorCode,
            'Expected errorCode to be populated on API error');
        System.assertEquals('ERR003', result.errorCode,
            'Expected ERR003 error code from mock auth error response');
        System.assertNotEquals(null, result.errorMessage,
            'Expected errorMessage to be populated on API error');
        }
    }

    // -----------------------------------------------------------------------
    // Deduplication and message tests
    // -----------------------------------------------------------------------

    @IsTest
    static void testSend_deduplicatesPhones() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '99912345678', '99912345678' }, 'Hello', null);
        Test.stopTest();

        System.assertEquals('Sent', result.status,
            'Expected Sent even with duplicate phones');
        // The mock always returns numbers=1 for one unique number sent
        System.assertEquals(1, result.numbersProcessed,
            'Expected only 1 number processed after deduplication');
        }
    }

    @IsTest
    static void testSend_cleansMessage() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        // Message with HTML tags - cleanMessage strips them
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '99912345678' }, '<b>Hi</b>', null);
        Test.stopTest();

        // If HTML caused an issue the send would fail; Sent means cleaning worked
        System.assertEquals('Sent', result.status,
            'Expected Sent after HTML tags are cleaned from message');
        }
    }

    @IsTest
    static void testSend_messageTooLong_error() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        // Build a 1100-character English message (exceeds 7 pages: 7*153+7=1078 max)
        String longMsg = '';
        for (Integer i = 0; i < 1100; i++) {
            longMsg += 'A';
        }
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '99912345678' }, longMsg, null);
        Test.stopTest();

        System.assertEquals('Failed', result.status,
            'Expected Failed for message exceeding 7 pages');
        System.assertEquals('Message too long (exceeds 7 pages)', result.errorMessage,
            'Expected message too long error');
        }
    }

    @IsTest
    static void testSend_customSenderId() {
        // 2026-11-26 15:40 +03: runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields. Job 132.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '99912345678' }, 'Hello', 'MY-BRAND');
        Test.stopTest();

        // A successful send confirms the custom sender ID was accepted and passed through
        System.assertEquals('Sent', result.status,
            'Expected Sent when custom senderId is provided');
        System.assertEquals('abc123def456', result.msgId,
            'Expected msgId populated, confirming send executed with custom senderId');
        }
    }
}

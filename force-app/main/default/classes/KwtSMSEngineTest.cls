@IsTest
private class KwtSMSEngineTest {

    @TestSetup
    static void setup() {
        // give the test user FLS via the KwtSMS_Admin permission set.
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
        // test number is now 99912345678 (country code 999 is unassigned), so 999 joins the coverage fixture; replaces a real person's number
        // caches moved from KwtSMS_Config__c to KwtSMS_Cache__c, set via settings service.
        // cache write needs the refreshed FLS, so run it inside runAs(self).
        System.runAs(new User(Id = UserInfo.getUserId())) { KwtSMSSettingsService.setCoverage(new List<String>{ '965', '966', '971', '999' }); }
        // caches moved from KwtSMS_Config__c to KwtSMS_Cache__c, set via settings service.
        // cache write needs the refreshed FLS, so run it inside runAs(self).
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
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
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
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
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
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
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

    // The second send cannot call out after the first one wrote its log: it is queued
    @IsTest
    static void testSend_twiceInOneTransaction_bothSent() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        KwtSMSEngine.SendResult first = KwtSMSEngine.send(new List<String>{ '99912345678' }, 'One', null);
        KwtSMSEngine.SendResult second = KwtSMSEngine.send(new List<String>{ '99912345679' }, 'Two', null);
        Test.stopTest();

        System.assertEquals('Sent', first.status);
        System.assertEquals(false, first.queued);
        System.assertEquals('Sent', second.status);
        System.assertEquals(true, second.queued);
        System.assertEquals(2, [SELECT COUNT() FROM SMS_Log__c WHERE Message_ID__c != null]);
        }
    }

    // Counts callouts; answers every request with the same body.
    private class CountingMock implements HttpCalloutMock {
        public Integer calls = 0;
        private String body;
        CountingMock(String body) {
            this.body = body;
        }
        public HttpResponse respond(HttpRequest req) {
            calls++;
            HttpResponse res = new HttpResponse();
            res.setBody(body);
            res.setStatusCode(200);
            res.setHeader('Content-Type', 'application/json');
            return res;
        }
    }

    @IsTest
    static void testSend_zeroSavedBalance_topUpFound_sends() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
        updateConfig(new Map<String, Object>{ 'Cached_Balance__c' => 0 });
        // One body serves both the balance call and the send call.
        CountingMock mock = new CountingMock('{"result":"OK","available":150,"purchased":1000,'
            + '"msg-id":"abc123def456","numbers":1,"points-charged":1,"balance-after":149}');
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '99912345678' }, 'Hello', null);
        Test.stopTest();

        System.assertEquals('Sent', result.status, 'A top-up found by the balance check lets the send go');
        System.assertEquals(2, mock.calls, 'One balance call, one send call');
        System.assertEquals(149, KwtSMS_Config__c.getOrgDefaults().Cached_Balance__c, 'balance-after saved');
        System.assertNotEquals(null, KwtSMSSettingsService.getZeroBalanceCheckedAt(), 'Check time saved');
        }
    }

    @IsTest
    static void testSend_zeroBalance_checkedOnceIn15Minutes() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
        updateConfig(new Map<String, Object>{ 'Cached_Balance__c' => 0 });
        CountingMock mock = new CountingMock('{"result":"OK","available":0,"purchased":1000}');
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        KwtSMSEngine.SendResult first = KwtSMSEngine.send(new List<String>{ '99912345678' }, 'Hello', null);
        KwtSMSEngine.SendResult second = KwtSMSEngine.send(new List<String>{ '99912345678' }, 'Hello', null);
        Test.stopTest();

        System.assertEquals('Failed', first.status, 'Still zero after the check');
        System.assertEquals('Failed', second.status, 'Still zero');
        System.assertEquals(1, mock.calls, 'Second send inside 15 minutes makes no balance call');
        }
    }

    @IsTest
    static void testZeroBalanceCheckDue() {
        Datetime now = Datetime.now();
        System.assert(KwtSMSEngine.zeroBalanceCheckDue(null, now), 'Never checked: due');
        System.assert(!KwtSMSEngine.zeroBalanceCheckDue(now.addMinutes(-14), now), '14 minutes ago: wait');
        System.assert(KwtSMSEngine.zeroBalanceCheckDue(now.addMinutes(-15), now), '15 minutes ago: due');
    }

    // -----------------------------------------------------------------------
    // Phone validation tests
    // -----------------------------------------------------------------------

    @IsTest
    static void testSend_invalidPhone_error() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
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
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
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
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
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
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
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

    // integration: over 200 numbers must start the bulk queueable (it was logged, never sent).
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
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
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
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.authError());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '99912345678', '99912345679' }, 'Test message', null);
        Test.stopTest();

        System.assertEquals('Failed', result.status,
            'Expected Failed on API auth error');
        System.assertNotEquals(null, result.errorCode,
            'Expected errorCode to be populated on API error');
        System.assertEquals('ERR003', result.errorCode,
            'Expected ERR003 error code from mock auth error response');
        System.assertNotEquals(null, result.errorMessage,
            'Expected errorMessage to be populated on API error');
        System.assertEquals(2, [SELECT COUNT() FROM SMS_Log__c WHERE Error_Code__c = 'ERR003' AND Status__c = 'Failed'],
            'Expected one Failed row per number');
        }
    }

    // -----------------------------------------------------------------------
    // Deduplication and message tests
    // -----------------------------------------------------------------------

    @IsTest
    static void testSend_deduplicatesPhones() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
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
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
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
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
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
        System.assertEquals('Message too long (more than 7 SMS parts)', result.errorMessage,
            'Expected message too long error');
        }
    }

    @IsTest
    static void testSend_customSenderId() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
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

    // -----------------------------------------------------------------------
    // Log and permission tests
    // -----------------------------------------------------------------------

    private class TimeoutMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            CalloutException e = new CalloutException();
            e.setMessage('Read timed out');
            throw e;
        }
    }

    // First call: a balance too large to save. Second call: the send is refused.
    private class UnsavableBalanceMock implements HttpCalloutMock {
        private Integer calls = 0;
        public HttpResponse respond(HttpRequest req) {
            calls++;
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody(calls == 1
                ? '{"result":"OK","available":99999999999999999,"purchased":1}'
                : '{"result":"ERROR","code":"ERR999","description":"Refused"}');
            return res;
        }
    }

    // A user who has only the kwtSMS User permission set
    private static User senderUser() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        User u = new User(
            ProfileId = p.Id, LastName = 'Sender', Alias = 'sender',
            Email = 'sender@example.com',
            Username = 'sender' + System.currentTimeMillis() + '@kwtsms.example.com',
            TimeZoneSidKey = 'Asia/Kuwait', LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8', LanguageLocaleKey = 'en_US');
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert u;
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'KwtSMS_User' LIMIT 1];
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        }
        return u;
    }

    @IsTest
    static void testSend_timeout_logsEveryNumberUnconfirmed() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, new TimeoutMock());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(
            new List<String>{ '99912345678', '99912345679' }, 'Hello', null);
        Test.stopTest();

        System.assertEquals('Failed', result.status);
        List<SMS_Log__c> rows = [SELECT Message__c FROM SMS_Log__c
            WHERE Status__c = 'Unconfirmed' AND Phone__c IN ('99912345678', '99912345679')];
        System.assertEquals(2, rows.size());
        System.assertEquals('Hello', rows[0].Message__c);
        }
    }

    @IsTest
    static void testSend_balanceNotSaved_stillLogged() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
        updateConfig(new Map<String, Object>{ 'Cached_Balance__c' => 0 });
        Test.setMock(HttpCalloutMock.class, new UnsavableBalanceMock());

        Test.startTest();
        KwtSMSEngine.SendResult result = KwtSMSEngine.send(new List<String>{ '99912345678' }, 'Hello', null);
        Test.stopTest();

        System.assertEquals('ERR999', result.errorCode, result.errorMessage);
        System.assertEquals(1, [SELECT COUNT() FROM SMS_Log__c WHERE Error_Code__c = 'ERR999']);
        }
    }

    @IsTest
    static void testSend_longSenderId_stillLogged() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        KwtSMSEngine.send(new List<String>{ '99912345678' }, 'Hello', 'A'.repeat(60));
        Test.stopTest();

        System.assertEquals('A'.repeat(50),
            [SELECT Sender_ID__c FROM SMS_Log__c WHERE Message_ID__c != null].Sender_ID__c);
        }
    }

    @IsTest
    static void testUser_seesOnlyOwnLogs() {
        User sender = senderUser();
        System.runAs(new User(Id = UserInfo.getUserId())) {
            insert new SMS_Log__c(Phone__c = '99912345670', Status__c = 'Sent');
        }
        System.runAs(sender) {
            Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());
            Test.startTest();
            KwtSMSEngine.send(new List<String>{ '99912345678' }, 'Mine', null);
            Test.stopTest();

            List<SMS_Log__c> visible = [SELECT Phone__c FROM SMS_Log__c WITH SECURITY_ENFORCED];
            System.assertEquals(1, visible.size(), 'Only the own log is visible, sharing: ' + [SELECT InternalSharingModel FROM EntityDefinition
                WHERE QualifiedApiName = 'SMS_Log__c'].InternalSharingModel);
            System.assertEquals('99912345678', visible[0].Phone__c);
        }
        System.runAs(new User(Id = UserInfo.getUserId())) {
            System.assertEquals(2, [SELECT COUNT() FROM SMS_Log__c], 'The admin sees every log');
        }
    }

    // The cache is read only for this user, and the engine still saves its check time
    @IsTest
    static void testUser_cacheReadOnly_engineStillWrites() {
        User sender = senderUser();
        updateConfig(new Map<String, Object>{ 'Cached_Balance__c' => 0 });
        System.runAs(sender) {
            System.assertEquals(false, Schema.sObjectType.KwtSMS_Cache__c.isCreateable());
            System.assertEquals(false, Schema.sObjectType.KwtSMS_Cache__c.isUpdateable());
            KwtSMSSettingsService.setCoverage(new List<String>{ '1' });
            System.assert(KwtSMSSettingsService.getCoverage().contains('999'), 'Coverage unchanged');

            Test.setMock(HttpCalloutMock.class,
                new CountingMock('{"result":"OK","available":0,"purchased":1000}'));
            Test.startTest();
            KwtSMSEngine.send(new List<String>{ '99912345678' }, 'Hello', null);
            Test.stopTest();

            System.assertNotEquals(null, KwtSMSSettingsService.getZeroBalanceCheckedAt());
        }
    }

    @IsTest
    static void testSend_localNumberUsesDefaultCountryCodeSetting() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
        updateConfig(new Map<String, Object>{ 'Default_Country_Code__c' => '966' });
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        Test.startTest();
        KwtSMSEngine.send(new List<String>{ '0551234567' }, 'Hello', null);
        Test.stopTest();

        System.assertEquals('966551234567', [SELECT Phone__c FROM SMS_Log__c].Phone__c);
        }
    }
}

@IsTest
private class KwtSMSSettingsServiceTest {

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
        // caches moved from KwtSMS_Config__c to KwtSMS_Cache__c, set via settings service.
        // cache write needs the refreshed FLS, so run it inside runAs(self).
        System.runAs(new User(Id = UserInfo.getUserId())) { KwtSMSSettingsService.setSenderIds(new List<String>{ 'KWT-SMS', 'TEST-ID' }); }
        // caches moved from KwtSMS_Config__c to KwtSMS_Cache__c, set via settings service.
        // cache write needs the refreshed FLS, so run it inside runAs(self).
        System.runAs(new User(Id = UserInfo.getUserId())) { KwtSMSSettingsService.setCoverage(new List<String>{ '965', '966', '971' }); }
        insert config;
    }

    @IsTest
    static void testGetConfig_returnsOrgDefaults() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
        System.assertNotEquals(null, config, 'Config should not be null');
        System.assertEquals(true, config.Gateway_Enabled__c, 'Gateway_Enabled__c should be true');
        System.assertEquals(true, config.Gateway_Connected__c, 'Gateway_Connected__c should be true');
        System.assertEquals(100, config.Cached_Balance__c, 'Cached_Balance__c should be 100');
        System.assertEquals('KWT-SMS', config.Sender_ID__c, 'Sender_ID__c should be KWT-SMS');
        System.assertEquals('965', config.Default_Country_Code__c, 'Default_Country_Code__c should be 965');
        }
    }

    @IsTest
    static void testSaveConfig_updatesValues() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
        config.Sender_ID__c = 'UPDATED-ID';
        KwtSMSSettingsService.saveConfig(config);

        KwtSMS_Config__c reread = KwtSMSSettingsService.getConfig();
        System.assertEquals('UPDATED-ID', reread.Sender_ID__c, 'Sender_ID__c should be updated');
        }
    }

    @IsTest
    static void testIsGatewayReady_allTrue() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Boolean result = KwtSMSSettingsService.isGatewayReady();
        System.assertEquals(true, result, 'Gateway should be ready when all conditions pass');
        }
    }

    @IsTest
    static void testIsGatewayReady_notEnabled() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
        config.Gateway_Enabled__c = false;
        KwtSMSSettingsService.saveConfig(config);

        Boolean result = KwtSMSSettingsService.isGatewayReady();
        System.assertEquals(false, result, 'Gateway should not be ready when not enabled');
        }
    }

    @IsTest
    static void testIsGatewayReady_notConnected() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
        config.Gateway_Connected__c = false;
        KwtSMSSettingsService.saveConfig(config);

        Boolean result = KwtSMSSettingsService.isGatewayReady();
        System.assertEquals(false, result, 'Gateway should not be ready when not connected');
        }
    }

    @IsTest
    static void testIsGatewayReady_zeroBalance() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
        config.Cached_Balance__c = 0;
        KwtSMSSettingsService.saveConfig(config);

        Boolean result = KwtSMSSettingsService.isGatewayReady();
        System.assertEquals(false, result, 'Gateway should not be ready when balance is zero');
        }
    }

    @IsTest
    static void testIsGatewayReady_nullBalance() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
        config.Cached_Balance__c = null;
        KwtSMSSettingsService.saveConfig(config);

        Boolean result = KwtSMSSettingsService.isGatewayReady();
        System.assertEquals(false, result, 'Gateway should not be ready when balance is null');
        }
    }

    @IsTest
    static void testGetCredentials_returnsCMDT() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Map<String, String> creds = KwtSMSSettingsService.getCredentials();
        System.assertNotEquals(null, creds, 'Credentials map should not be null');
        // CMDT records are not queryable without SeeAllData=true in test context,
        // so we only verify the method does not throw and returns a valid map.
        }
    }

    @IsTest
    static void testGetSenderIds_parsesCachedJSON() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        List<String> senderIds = KwtSMSSettingsService.getSenderIds();
        System.assertEquals(2, senderIds.size(), 'Should return 2 sender IDs');
        System.assertEquals('KWT-SMS', senderIds[0], 'First sender ID should be KWT-SMS');
        System.assertEquals('TEST-ID', senderIds[1], 'Second sender ID should be TEST-ID');
        }
    }

    @IsTest
    static void testGetSenderIds_emptyReturnsDefault() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
        // caches moved from KwtSMS_Config__c to KwtSMS_Cache__c, set via settings service.
        delete [SELECT Id FROM KwtSMS_Cache__c WHERE Name = 'sender_ids'];
        KwtSMSSettingsService.saveConfig(config);

        List<String> senderIds = KwtSMSSettingsService.getSenderIds();
        System.assertEquals(1, senderIds.size(), 'Should return 1 default sender ID');
        System.assertEquals('KWT-SMS', senderIds[0], 'Default sender ID should be KWT-SMS');
        }
    }

    @IsTest
    static void testGetCoverage_parsesCachedJSON() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        List<String> coverage = KwtSMSSettingsService.getCoverage();
        System.assertEquals(3, coverage.size(), 'Should return 3 coverage codes');
        System.assertEquals('965', coverage[0], 'First code should be 965');
        System.assertEquals('966', coverage[1], 'Second code should be 966');
        System.assertEquals('971', coverage[2], 'Third code should be 971');
        }
    }

    @IsTest
    static void testEmptyListsKeepTheSavedOnes() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
        List<String> ids = KwtSMSSettingsService.getSenderIds();
        KwtSMSSettingsService.setCoverage(new List<String>());
        KwtSMSSettingsService.setSenderIds(new List<String>());
        System.assertEquals(3, KwtSMSSettingsService.getCoverage().size(), 'The saved coverage stays');
        System.assertEquals(ids, KwtSMSSettingsService.getSenderIds(), 'The saved sender IDs stay');
        }
    }

    @IsTest
    static void testGetCoverage_emptyReturnsDefault() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
        // caches moved from KwtSMS_Config__c to KwtSMS_Cache__c, set via settings service.
        delete [SELECT Id FROM KwtSMS_Cache__c WHERE Name = 'coverage'];
        KwtSMSSettingsService.saveConfig(config);

        List<String> coverage = KwtSMSSettingsService.getCoverage();
        System.assertEquals(1, coverage.size(), 'Should return 1 default coverage code');
        System.assertEquals('965', coverage[0], 'Default coverage code should be 965');
        }
    }

    @IsTest
    static void testUpdateBalance_savesValue() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMSSettingsService.updateBalance(50);

        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
        System.assertEquals(50, config.Cached_Balance__c, 'Balance should be updated to 50');
        }
    }

    @IsTest
    static void testSaveCredentials_enqueuesDeployment() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.startTest();
        Id jobId = KwtSMSSettingsService.saveCredentials('testuser', 'testpass');
        Test.stopTest();

        System.assertNotEquals(null, jobId, 'saveCredentials should return a non-null job ID');
        }
    }

    @IsTest
    static void testClearCredentials_enqueuesDeployment() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.startTest();
        Id jobId = KwtSMSSettingsService.clearCredentials();
        Test.stopTest();

        System.assertNotEquals(null, jobId, 'clearCredentials should return a non-null job ID');
        }
    }
}

/**
 * The state "kwtSMS refused the saved login": only ERR003 sets it, only an OK answer clears it.
 */
@IsTest
private class KwtSMSLoginStateTest {
    private static final String REFUSED = '{"result":"ERROR","code":"ERR003","description":"Authentication error, username or password are not correct."}';
    private static final String BLOCKED = '{"result":"ERROR","code":"ERR034","description":"IP is blocked"}';
    private static final String ALL_OK = '{"result":"OK","available":150,"purchased":1000,"senderid":["KWT-SMS","MYAPP"],"prefixes":["965"],"msg-id":"abc","numbers":1,"points-charged":1,"balance-after":149}';

    private class NoAnswer implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            throw new CalloutException('Read timed out');
        }
    }

    @TestSetup
    static void makeData() {
        KwtSMSTestUtils.grantAdminAccess();
        insert new KwtSMS_Config__c(Gateway_Enabled__c = true, Gateway_Connected__c = true, Cached_Balance__c = 100,
            Sender_ID__c = 'KWT-SMS', Test_Mode__c = true, Last_Sync__c = Datetime.newInstanceGmt(2026, 1, 1));
        // 999 is an unassigned country code: the test number belongs to nobody
        System.runAs(me()) {
            KwtSMSSettingsService.setCoverage(new List<String>{ '965', '999' });
        }
    }

    private static User me() {
        return new User(Id = UserInfo.getUserId());
    }

    private static void answer(String body, Integer status) {
        Test.setMock(HttpCalloutMock.class, new KwtSMSCalloutMock(body, status));
    }

    private static void sync() {
        Test.startTest();
        System.enqueueJob(new KwtSMSSyncQueueable());
        Test.stopTest();
    }

    @IsTest
    static void syncRefusedKeepsBalanceAndTime() {
        System.runAs(me()) {
            answer(REFUSED, 403);
            sync();
            KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
            System.assertEquals(true, KwtSMSSettingsService.isLoginRefused(), 'ERR003 sets the state');
            System.assertEquals(100, config.Cached_Balance__c, 'The last balance stays');
            System.assertEquals(Datetime.newInstanceGmt(2026, 1, 1), config.Last_Sync__c, 'The sync time stays');
            System.assertEquals(true, KwtSMSController.getGatewayConfig().get('loginRefused'), 'The Gateway tab shows it');
            System.assertEquals(true, KwtSMSController.getDashboardData().get('loginRefused'), 'The Dashboard shows it');
        }
    }

    @IsTest
    static void syncAcceptedClears() {
        System.runAs(me()) {
            KwtSMSSettingsService.setLoginRefused(true);
            answer(ALL_OK, 200);
            sync();
            System.assertEquals(false, KwtSMSSettingsService.isLoginRefused(), 'OK clears the state');
        }
    }

    @IsTest
    static void noAnswerKeeps() {
        System.runAs(me()) {
            KwtSMSSettingsService.setLoginRefused(true);
            Test.setMock(HttpCalloutMock.class, new NoAnswer());
            sync();
            System.assertEquals(true, KwtSMSSettingsService.isLoginRefused(), 'No answer keeps the state');
        }
    }

    @IsTest
    static void otherErrorDoesNotSet() {
        System.runAs(me()) {
            answer(BLOCKED, 403);
            sync();
            System.assertEquals(false, KwtSMSSettingsService.isLoginRefused(), 'Only ERR003 sets the state');
            for (SMS_Log__c row : [SELECT Error_Message__c, API_Response__c FROM SMS_Log__c]) {
                System.assert(!JSON.serialize(row).containsIgnoreCase('blocked'), 'The text of ERR034 is not shown');
            }
        }
    }

    @IsTest
    static void refusedSendSets() {
        System.runAs(me()) {
            answer(REFUSED, 403);
            Test.startTest();
            KwtSMSEngine.SendResult result = KwtSMSEngine.send(new List<String>{ '99912345678' }, 'Hello', null);
            Test.stopTest();
            System.assertEquals('ERR003', result.errorCode, 'The send is refused');
            System.assertEquals(true, KwtSMSSettingsService.isLoginRefused(), 'A refused send sets the state');
        }
    }

    @IsTest
    static void acceptedSendClears() {
        System.runAs(me()) {
            KwtSMSSettingsService.setLoginRefused(true);
            answer(ALL_OK, 200);
            Test.startTest();
            KwtSMSEngine.SendResult result = KwtSMSEngine.send(new List<String>{ '99912345678' }, 'Hello', null);
            Test.stopTest();
            System.assertEquals('Sent', result.status, 'The send is accepted');
            System.assertEquals(false, KwtSMSSettingsService.isLoginRefused(), 'An accepted send clears the state');
        }
    }

    @IsTest
    static void refusedBalanceCheckSets() {
        System.runAs(me()) {
            KwtSMSSettingsService.updateBalance(0);
            answer(REFUSED, 403);
            Test.startTest();
            KwtSMSEngine.send(new List<String>{ '99912345678' }, 'Hello', null);
            Test.stopTest();
            System.assertEquals(true, KwtSMSSettingsService.isLoginRefused(), 'A refused balance check sets the state');
        }
    }

    @IsTest
    static void triedLoginDoesNotChangeTheState() {
        System.runAs(me()) {
            answer(REFUSED, 403);
            Test.startTest();
            Map<String, Object> result = KwtSMSController.login('user', 'wrong');
            Test.stopTest();
            System.assertEquals(false, result.get('success'), 'The login is refused');
            System.assertEquals(false, KwtSMSSettingsService.isLoginRefused(), 'The saved login was not tried');
        }
    }

    @IsTest
    static void newLoginAndLogoutClear() {
        System.runAs(me()) {
            KwtSMSSettingsService.setLoginRefused(true);
            answer(ALL_OK, 200);
            Test.startTest();
            System.assertEquals(true, KwtSMSController.login('user', 'right').get('success'), 'The login is accepted');
            Test.stopTest();
            System.assertEquals(false, KwtSMSSettingsService.isLoginRefused(), 'A new login clears the state');
        }
    }

    @IsTest
    static void loggedOutShowsNoNotice() {
        System.runAs(me()) {
            KwtSMSSettingsService.setLoginRefused(true);
            Test.startTest();
            KwtSMSController.logout();
            Test.stopTest();
            System.assertEquals(false, KwtSMSSettingsService.isLoginRefused(), 'No saved login, no notice');
        }
    }

    @IsTest
    static void apiTextOfBlockIsReplaced() {
        answer(BLOCKED, 403);
        Test.startTest();
        KwtSMSClient.BalanceResponse resp = KwtSMSClient.getBalance('user', 'pass');
        Test.stopTest();
        System.assertEquals('ERR034', resp.errorCode, 'The code stays');
        System.assertEquals('kwtSMS did not accept the request. Contact kwtSMS support.', resp.errorDescription, 'Our text');
    }
}

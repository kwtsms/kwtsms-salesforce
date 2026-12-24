@IsTest
private class KwtSMSLogCleanupBatchTest {

    private static List<SMS_Log__c> buildLogs(Integer count) {
        List<SMS_Log__c> logs = new List<SMS_Log__c>();
        for (Integer i = 0; i < count; i++) {
            logs.add(new SMS_Log__c(Status__c = 'Sent', Log_Level__c = 'INFO'));
        }
        return logs;
    }

    @TestSetup
    static void setup() {
        KwtSMSTestUtils.grantAdminAccess();
        insert buildLogs(300);
    }

    // Tests count the batch job's rows in the same 10,000 limit, so a lower first step stands in for 9,000
    @IsTest
    static void testClearLogs_restGoesToBatch() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMSController.clearNowLimit = 100;

        Test.startTest();
        Boolean finished = KwtSMSController.clearLogs();
        Test.stopTest();

        System.assertEquals(false, finished, 'The rest goes to the batch job');
        System.assertEquals(0, [SELECT COUNT() FROM SMS_Log__c]);
        }
    }
}

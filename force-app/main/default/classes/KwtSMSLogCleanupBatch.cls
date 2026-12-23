public with sharing class KwtSMSLogCleanupBatch implements Database.Batchable<SObject> {

    public Database.QueryLocator start(Database.BatchableContext context) {
        return Database.getQueryLocator('SELECT Id FROM SMS_Log__c WITH SECURITY_ENFORCED');
    }

    public void execute(Database.BatchableContext context, List<SObject> scope) {
        delete scope;
    }

    public void finish(Database.BatchableContext context) {
        // nothing to do
    }
}

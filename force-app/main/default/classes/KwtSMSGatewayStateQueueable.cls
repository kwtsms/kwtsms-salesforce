/**
 * Saves the gateway state after a login or a logout.
 * Salesforce does not allow the credentials (metadata) and these records in one transaction,
 * so the controller saves the credentials and this job saves the rest. It never holds credentials.
 */
public with sharing class KwtSMSGatewayStateQueueable implements Queueable {
    private final Boolean connected;
    private final Decimal balance;
    private final List<String> senderIds;
    private final List<String> coverage;

    public KwtSMSGatewayStateQueueable(Boolean connected, Decimal balance, List<String> senderIds, List<String> coverage) {
        this.connected = connected;
        this.balance = balance;
        this.senderIds = senderIds;
        this.coverage = coverage;
    }

    public void execute(QueueableContext context) {
        KwtSMSSettingsService.setSenderIds(senderIds);
        KwtSMSSettingsService.setCoverage(coverage);
        // a new login was accepted, or there is no saved login any more
        KwtSMSSettingsService.setLoginRefused(false);
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
        config.Gateway_Connected__c = connected;
        config.Cached_Balance__c = balance;
        config.Last_Sync__c = connected ? Datetime.now() : null;
        KwtSMSSettingsService.saveConfig(config);
        KwtSMSLogger.logInfo(connected ? 'LOGIN' : 'LOGOUT', connected ? 'Gateway login successful' : 'Gateway logout');
        KwtSMSLogger.flush();
    }
}

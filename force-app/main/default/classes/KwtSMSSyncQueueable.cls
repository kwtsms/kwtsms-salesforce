public with sharing class KwtSMSSyncQueueable implements Queueable, Database.AllowsCallouts {
    public void execute(QueueableContext context) {
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
        Map<String, String> creds = KwtSMSSettingsService.getCredentials();
        String username = creds.get('username');
        String password = creds.get('password');

        try {
            KwtSMSClient.BalanceResponse balance = KwtSMSClient.getBalance(username, password);
            Boolean refused = KwtSMSClient.loginRefused(balance.result, balance.errorCode);
            if (balance.result != 'OK') {
                KwtSMSSettingsService.setLoginRefused(refused);
                KwtSMSLogger.logError('SYNC', 'Daily sync failed: ' + balance.errorCode + ' ' + balance.errorDescription);
                KwtSMSLogger.flush();
                return;
            }
            config.Cached_Balance__c = balance.available;

            List<String> senderIds = KwtSMSClient.getSenderIds(username, password);
            List<String> coverage = KwtSMSClient.getCoverage(username, password);
            // both callouts first, cache DML after (DML between callouts throws "uncommitted work pending").
            if (senderIds != null && !senderIds.isEmpty()) {
                KwtSMSSettingsService.setSenderIds(senderIds);
            }
            if (coverage != null && !coverage.isEmpty()) {
                KwtSMSSettingsService.setCoverage(coverage);
            }

            KwtSMSSettingsService.setLoginRefused(refused);
            config.Last_Sync__c = Datetime.now();
            KwtSMSSettingsService.saveConfig(config);
            KwtSMSLogger.logInfo('SYNC', 'Daily sync completed successfully');
        } catch (Exception e) {
            KwtSMSLogger.logError('SYNC', 'Daily sync failed: ' + e.getMessage());
        }
        KwtSMSLogger.flush();
    }
}

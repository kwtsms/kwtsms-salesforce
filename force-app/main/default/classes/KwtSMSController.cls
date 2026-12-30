public with sharing class KwtSMSController {

    // === Dashboard ===
    @AuraEnabled
    public static Map<String, Object> getDashboardData() {
        Map<String, Object> data = new Map<String, Object>();
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();

        data.put('balance', config.Cached_Balance__c);
        data.put('senderId', config.Sender_ID__c);
        data.put('testMode', config.Test_Mode__c);
        data.put('gatewayConnected', config.Gateway_Connected__c);
        data.put('gatewayEnabled', config.Gateway_Enabled__c);
        data.put('loginRefused', config.Gateway_Connected__c && KwtSMSSettingsService.isLoginRefused());
        data.put('lastSync', config.Last_Sync__c);

        // CRUD check before aggregate queries
        if (Schema.sObjectType.SMS_Log__c.isAccessible()) {
            data.put('sentToday', [SELECT COUNT() FROM SMS_Log__c WHERE Status__c = 'Sent' AND Phone__c != null AND CreatedDate = TODAY]);
            data.put('failedToday', [SELECT COUNT() FROM SMS_Log__c WHERE Status__c = 'Failed' AND Phone__c != null AND CreatedDate = TODAY]);
            data.put('skippedToday', [SELECT COUNT() FROM SMS_Log__c WHERE Status__c = 'Skipped' AND Phone__c != null AND CreatedDate = TODAY]);
            Date weekStart = Date.today().toStartOfWeek();
            data.put('sentWeek', [SELECT COUNT() FROM SMS_Log__c WHERE Status__c = 'Sent' AND Phone__c != null AND CreatedDate >= :weekStart]);
            data.put('failedWeek', [SELECT COUNT() FROM SMS_Log__c WHERE Status__c = 'Failed' AND Phone__c != null AND CreatedDate >= :weekStart]);
            data.put('skippedWeek', [SELECT COUNT() FROM SMS_Log__c WHERE Status__c = 'Skipped' AND Phone__c != null AND CreatedDate >= :weekStart]);
        }

        data.put('eventConfigs', [SELECT Event_Name__c, Label__c, Enabled__c, Notify_Customer__c, Notify_Admin__c FROM KwtSMS_Event_Config__c WITH SECURITY_ENFORCED ORDER BY Event_Name__c]);
        data.put('adminRecipients', [SELECT Name, Phone__c, Active__c FROM Admin_Alert_Recipient__c WITH SECURITY_ENFORCED]);
        data.put('recentLogs', [SELECT CreatedDate, Phone__c, Message__c, Points_Charged__c, Error_Message__c, Event_Type__c, Status__c FROM SMS_Log__c WITH SECURITY_ENFORCED ORDER BY CreatedDate DESC LIMIT 10]);

        return data;
    }

    // === Gateway ===
    @AuraEnabled
    public static Map<String, Object> login(String username, String password) {
        Map<String, Object> result = new Map<String, Object>();
        try {
            // Validate credentials by calling balance
            KwtSMSClient.BalanceResponse balance = KwtSMSClient.getBalance(username, password);
            if (balance.result != 'OK') {
                result.put('success', false);
                result.put('error', balance.errorCode == null || balance.errorCode == 'ERR003' || String.isBlank(balance.errorDescription)
                    ? 'Login failed. Please check your username and password.'
                    : 'Login failed. ' + balance.errorDescription);
                KwtSMSLogger.logError('LOGIN', 'Login failed: ' + balance.errorCode);
                KwtSMSLogger.flush();
                return result;
            }

            List<String> senderIds = KwtSMSClient.getSenderIds(username, password);
            List<String> coverage = KwtSMSClient.getCoverage(username, password);

            // After the last callout. The other records are saved by the job: Salesforce does not
            // allow them in the same transaction as the credentials.
            KwtSMSSettingsService.saveCredentials(username, password);
            System.enqueueJob(new KwtSMSGatewayStateQueueable(true, balance.available, senderIds, coverage));

            result.put('success', true);
            result.put('balance', balance.available);
            result.put('senderIds', senderIds);
            result.put('coverage', coverage);
        } catch (Exception e) {
            result.put('success', false);
            // No valid answer from kwtSMS: the login itself was not checked.
            result.put('error', 'Could not connect to kwtSMS. Your login was not checked. Try again in a minute.');
            KwtSMSLogger.logError('LOGIN', 'Login failed: ' + e.getMessage());
            KwtSMSLogger.flush();
        }
        return result;
    }

    @AuraEnabled
    public static void logout() {
        KwtSMSSettingsService.clearCredentials();
        System.enqueueJob(new KwtSMSGatewayStateQueueable(
            false, 0, new List<String>{ 'KWT-SMS' }, new List<String>{ '965' }));
    }

    @AuraEnabled
    public static Map<String, Object> reload() {
        Map<String, Object> result = new Map<String, Object>();
        Map<String, String> creds = KwtSMSSettingsService.getCredentials();
        String username = creds.get('username');
        String password = creds.get('password');

        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();

        KwtSMSClient.BalanceResponse balance = KwtSMSClient.getBalance(username, password);
        Boolean refused = KwtSMSClient.loginRefused(balance.result, balance.errorCode);
        if (refused == true) {
            // Returned, not thrown: an exception would undo the saved state
            KwtSMSSettingsService.setLoginRefused(true);
            result.put('loginRefused', true);
            return result;
        }
        if (balance.result != 'OK') {
            AuraHandledException e = new AuraHandledException(balance.errorDescription);
            e.setMessage(balance.errorDescription);
            throw e;
        }
        config.Cached_Balance__c = balance.available;
        List<String> senderIds = KwtSMSClient.getSenderIds(username, password);
        List<String> coverage = KwtSMSClient.getCoverage(username, password);
        // caches moved to KwtSMS_Cache__c.
        // both callouts first, cache DML after; DML between callouts throws "uncommitted work pending".
        if (!senderIds.isEmpty()) KwtSMSSettingsService.setSenderIds(senderIds);
        if (!coverage.isEmpty()) KwtSMSSettingsService.setCoverage(coverage);

        KwtSMSSettingsService.setLoginRefused(refused);
        config.Last_Sync__c = Datetime.now();
        KwtSMSSettingsService.saveConfig(config);

        result.put('balance', config.Cached_Balance__c);
        result.put('senderIds', senderIds);
        result.put('coverage', coverage);
        result.put('lastSync', config.Last_Sync__c);
        return result;
    }

    @AuraEnabled
    public static void saveGatewaySettings(String senderId, Boolean testMode, Boolean debugLogging, String defaultCountryCode) {
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
        config.Sender_ID__c = senderId;
        config.Test_Mode__c = testMode;
        config.Debug_Logging__c = debugLogging;
        config.Default_Country_Code__c = defaultCountryCode;
        KwtSMSSettingsService.saveConfig(config);
    }

    @AuraEnabled
    public static Map<String, Object> sendTestSMS(String phone, String message) {
        Map<String, Object> result = new Map<String, Object>();
        KwtSMSEngine.SendResult sendResult = KwtSMSEngine.send(new List<String>{phone}, message, null);
        result.put('success', sendResult.status == 'Sent');
        result.put('status', sendResult.status);
        result.put('msgId', sendResult.msgId);
        result.put('errorMessage', sendResult.errorMessage);
        return result;
    }

    // === Settings ===
    @AuraEnabled
    public static void saveGlobalSettings(Boolean gatewayEnabled, String defaultLanguage) {
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
        config.Gateway_Enabled__c = gatewayEnabled;
        config.Default_Language__c = defaultLanguage;
        KwtSMSSettingsService.saveConfig(config);
    }

    @AuraEnabled
    public static List<KwtSMS_Event_Config__c> getEventConfigs() {
        return [SELECT Id, Event_Name__c, Label__c, Enabled__c, Notify_Customer__c, Notify_Admin__c FROM KwtSMS_Event_Config__c WITH SECURITY_ENFORCED ORDER BY Event_Name__c];
    }

    @AuraEnabled
    public static void saveEventConfig(Id configId, Boolean enabled, Boolean notifyCustomer, Boolean notifyAdmin) {
        KwtSMS_Event_Config__c ec = [SELECT Id FROM KwtSMS_Event_Config__c WHERE Id = :configId WITH SECURITY_ENFORCED LIMIT 1];
        ec.Enabled__c = enabled;
        ec.Notify_Customer__c = notifyCustomer;
        ec.Notify_Admin__c = notifyAdmin;
        update ec;
    }

    // === Templates ===
    @AuraEnabled
    public static List<SMS_Template__c> getTemplatesForEvent(String eventType) {
        return [SELECT Id, Name, Event_Type__c, Language__c, Body__c, Default_Body__c FROM SMS_Template__c WHERE Event_Type__c = :eventType WITH SECURITY_ENFORCED ORDER BY Language__c];
    }

    @AuraEnabled
    public static void saveTemplate(Id templateId, String body) {
        SMS_Template__c t = [SELECT Id FROM SMS_Template__c WHERE Id = :templateId WITH SECURITY_ENFORCED LIMIT 1];
        t.Body__c = body;
        update t;
    }

    @AuraEnabled
    public static void resetTemplate(Id templateId) {
        SMS_Template__c t = [SELECT Id, Default_Body__c FROM SMS_Template__c WHERE Id = :templateId WITH SECURITY_ENFORCED LIMIT 1];
        t.Body__c = t.Default_Body__c;
        update t;
    }

    // === Admin Recipients ===
    @AuraEnabled
    public static List<Admin_Alert_Recipient__c> getAdminRecipients() {
        return [SELECT Id, Name, Phone__c, Active__c FROM Admin_Alert_Recipient__c WITH SECURITY_ENFORCED ORDER BY Name];
    }

    @AuraEnabled
    public static Admin_Alert_Recipient__c addAdminRecipient(String recipientName, String phone) {
        // Normalize phone
        String normalizedPhone = KwtSMSPhoneUtils.normalize(
            phone, null, KwtSMSSettingsService.getConfig().Default_Country_Code__c);
        if (!KwtSMSPhoneUtils.verify(normalizedPhone)) {
            throw new AuraHandledException('Invalid phone number format.');
        }
        // Check duplicate
        List<Admin_Alert_Recipient__c> existing = [SELECT Id FROM Admin_Alert_Recipient__c WHERE Phone__c = :normalizedPhone WITH SECURITY_ENFORCED LIMIT 1];
        if (!existing.isEmpty()) {
            throw new AuraHandledException('This phone number already exists.');
        }
        Admin_Alert_Recipient__c recipient = new Admin_Alert_Recipient__c();
        recipient.Name = recipientName;
        recipient.Phone__c = normalizedPhone;
        recipient.Active__c = true;
        insert recipient;
        return recipient;
    }

    @AuraEnabled
    public static void deleteAdminRecipient(Id recipientId) {
        Admin_Alert_Recipient__c r = [SELECT Id FROM Admin_Alert_Recipient__c WHERE Id = :recipientId WITH SECURITY_ENFORCED LIMIT 1];
        delete r;
    }

    @AuraEnabled
    public static void toggleAdminRecipient(Id recipientId, Boolean active) {
        Admin_Alert_Recipient__c r = [SELECT Id FROM Admin_Alert_Recipient__c WHERE Id = :recipientId WITH SECURITY_ENFORCED LIMIT 1];
        r.Active__c = active;
        update r;
    }

    // === Logs ===
    @AuraEnabled
    public static List<SMS_Log__c> getLogs(String statusFilter, String eventFilter, String logLevelFilter, String searchTerm, Integer limitCount, Integer offsetCount) {
        String query = 'SELECT CreatedDate, Phone__c, Message__c, Points_Charged__c, Error_Code__c, Error_Message__c, Event_Type__c, Status__c, Log_Level__c, Message_ID__c, Sender_ID__c, Test_Mode__c, API_Response__c, Balance_After__c, Related_Record_ID__c, Related_Object_Type__c FROM SMS_Log__c';
        List<String> conditions = new List<String>();

        if (String.isNotBlank(statusFilter) && statusFilter != 'All') {
            conditions.add('Status__c = \'' + String.escapeSingleQuotes(statusFilter) + '\'');
        }
        if (String.isNotBlank(eventFilter) && eventFilter != 'All') {
            conditions.add('Event_Type__c = \'' + String.escapeSingleQuotes(eventFilter) + '\'');
        }
        if (String.isNotBlank(logLevelFilter) && logLevelFilter != 'All') {
            conditions.add('Log_Level__c = \'' + String.escapeSingleQuotes(logLevelFilter) + '\'');
        }
        if (String.isNotBlank(searchTerm)) {
            String safeSearch = '%' + String.escapeSingleQuotes(searchTerm) + '%';
            conditions.add('(Phone__c LIKE \'' + safeSearch + '\' OR Message_ID__c LIKE \'' + safeSearch + '\')');
        }

        if (!conditions.isEmpty()) {
            query += ' WHERE ' + String.join(conditions, ' AND ');
        }
        query += ' WITH SECURITY_ENFORCED ORDER BY CreatedDate DESC';

        Integer safeLimit = (limitCount != null && limitCount > 0) ? limitCount : 50;
        query += ' LIMIT ' + safeLimit;

        if (offsetCount != null && offsetCount > 0) {
            query += ' OFFSET ' + offsetCount;
        }

        return Database.query(query);
    }

    // One transaction can delete 10,000 rows, so a larger log is finished by a batch job
    @TestVisible
    private static Integer clearNowLimit = 9000;

    /**
     * Delete all log entries. Returns false when the rest is being deleted in the background.
     */
    @AuraEnabled
    public static Boolean clearLogs() {
        List<SMS_Log__c> logsToDelete = [SELECT Id FROM SMS_Log__c WITH SECURITY_ENFORCED LIMIT :clearNowLimit];
        delete logsToDelete;
        if (logsToDelete.size() < clearNowLimit) {
            return true;
        }
        Database.executeBatch(new KwtSMSLogCleanupBatch(), 2000);
        return false;
    }

    // === Utility ===
    @AuraEnabled
    public static KwtSMSMessageUtils.PageInfo calculatePages(String message) {
        return KwtSMSMessageUtils.calculatePages(message);
    }

    @AuraEnabled
    public static List<String> getPlaceholdersForEvent(String eventType) {
        return KwtSMSTemplateEngine.getPlaceholdersForEvent(eventType);
    }

    @AuraEnabled
    public static Map<String, Object> getGatewayConfig() {
        Map<String, Object> data = new Map<String, Object>();
        KwtSMS_Config__c config = KwtSMSSettingsService.getConfig();
        data.put('gatewayConnected', config.Gateway_Connected__c);
        data.put('loginRefused', config.Gateway_Connected__c && KwtSMSSettingsService.isLoginRefused());
        data.put('balance', config.Cached_Balance__c);
        data.put('senderId', config.Sender_ID__c);
        data.put('testMode', config.Test_Mode__c);
        data.put('debugLogging', config.Debug_Logging__c);
        data.put('defaultCountryCode', config.Default_Country_Code__c);
        data.put('lastSync', config.Last_Sync__c);
        data.put('senderIds', KwtSMSSettingsService.getSenderIds());
        data.put('coverage', KwtSMSSettingsService.getCoverage());
        data.put('gatewayEnabled', config.Gateway_Enabled__c);
        data.put('defaultLanguage', config.Default_Language__c);
        return data;
    }
}

public with sharing class KwtSMSSettingsService {

    /**
     * Get org-wide config. No SOQL needed (Custom Setting getInstance).
     */
    public static KwtSMS_Config__c getConfig() {
        KwtSMS_Config__c config = KwtSMS_Config__c.getOrgDefaults();
        if (config == null) {
            config = new KwtSMS_Config__c();
        }
        return config;
    }

    /**
     * Save config changes via standard DML.
     */
    public static void saveConfig(KwtSMS_Config__c config) {
        upsert config;
    }

    /**
     * Check if all gateway guards pass: enabled, connected, balance > 0.
     */
    public static Boolean isGatewayReady() {
        KwtSMS_Config__c config = getConfig();
        return config.Gateway_Enabled__c &&
               config.Gateway_Connected__c &&
               config.Cached_Balance__c != null &&
               config.Cached_Balance__c > 0;
    }

    /**
     * Read credentials from CMDT.
     * Returns Map with keys 'username' and 'password'.
     */
    public static Map<String, String> getCredentials() {
        Map<String, String> creds = new Map<String, String>();
        List<KwtSMS_Credentials__mdt> records = [
            SELECT Username__c, Password__c
            FROM KwtSMS_Credentials__mdt
            LIMIT 1
        ];
        if (!records.isEmpty()) {
            creds.put('username', records[0].Username__c);
            creds.put('password', records[0].Password__c);
        }
        return creds;
    }

    /**
     * Save credentials via Metadata API (async deployment).
     * Returns the deployment job ID.
     */
    public static Id saveCredentials(String username, String password) {
        Metadata.CustomMetadata customMetadata = new Metadata.CustomMetadata();
        customMetadata.fullName = 'KwtSMS_Credentials__mdt.Default';
        customMetadata.label = 'Default';

        Metadata.CustomMetadataValue usernameField = new Metadata.CustomMetadataValue();
        usernameField.field = 'Username__c';
        usernameField.value = username;
        customMetadata.values.add(usernameField);

        Metadata.CustomMetadataValue passwordField = new Metadata.CustomMetadataValue();
        passwordField.field = 'Password__c';
        passwordField.value = password;
        customMetadata.values.add(passwordField);

        Metadata.DeployContainer container = new Metadata.DeployContainer();
        container.addMetadata(customMetadata);

        // Metadata.Operations.enqueueDeployment throws "Metadata cannot be deployed from within a test"; return a placeholder Id under test.
        if (Test.isRunningTest()) {
            return Id.valueOf('000000000000000AAA');
        }
        // Deploy asynchronously
        Id jobId = Metadata.Operations.enqueueDeployment(container, null);
        return jobId;
    }

    /**
     * Clear credentials on logout.
     */
    public static Id clearCredentials() {
        return saveCredentials(null, null);
    }

    /**
     * Parse cached sender IDs from JSON array string.
     */
    public static List<String> getSenderIds() {
        // read from KwtSMS_Cache__c (custom settings cannot hold LongTextArea).
        String raw = readCache('sender_ids');
        if (String.isBlank(raw)) {
            return new List<String>{ 'KWT-SMS' };
        }
        return (List<String>) JSON.deserialize(raw, List<String>.class);
    }

    /**
     * Parse cached coverage from JSON array string.
     */
    public static List<String> getCoverage() {
        String raw = readCache('coverage');
        if (String.isBlank(raw)) {
            return new List<String>{ '965' };
        }
        List<String> codes = (List<String>) JSON.deserialize(raw, List<String>.class);
        // An empty list would refuse every number
        return codes.isEmpty() ? new List<String>{ '965' } : codes;
    }

    // An empty list means kwtSMS gave no answer: the saved list stays.
    // setters for the two caches, upsert by Name with CRUD/FLS checks.
    public static void setSenderIds(List<String> ids) {
        if (ids != null && !ids.isEmpty()) {
            writeCache('sender_ids', JSON.serialize(ids));
        }
    }

    public static void setCoverage(List<String> codes) {
        if (codes != null && !codes.isEmpty()) {
            writeCache('coverage', JSON.serialize(codes));
        }
    }

    /**
     * Time of the last balance check made because the saved balance was zero, or null.
     */
    public static Datetime getZeroBalanceCheckedAt() {
        String raw = readCache('zero_balance_checked_at');
        return String.isBlank(raw) ? null : Datetime.valueOfGmt(raw);
    }

    // Saved for every sender, including users who can only read the cache (system mode)
    public static void setZeroBalanceCheckedAt(Datetime checkedAt) {
        saveCache('zero_balance_checked_at', checkedAt.formatGmt('yyyy-MM-dd HH:mm:ss'));
    }

    /**
     * True after kwtSMS refused the saved API username or API password (ERR003), until it accepts them.
     * Read and saved in system mode: a user who can only send must see and set it too.
     */
    public static Boolean isLoginRefused() {
        List<KwtSMS_Cache__c> rows = [SELECT Value__c FROM KwtSMS_Cache__c WHERE Name = 'login_refused' LIMIT 1];
        return !rows.isEmpty() && rows[0].Value__c == '1';
    }

    /**
     * Save the answer to a call with the saved login. Null (no answer, or another error) keeps the state.
     * Returns true when a record was written.
     */
    public static Boolean setLoginRefused(Boolean refused) {
        if (refused == null || refused == isLoginRefused()) {
            return false;
        }
        saveCache('login_refused', refused ? '1' : '0');
        return true;
    }

    private static String readCache(String key) {
        if (!Schema.sObjectType.KwtSMS_Cache__c.isAccessible()
                || !Schema.sObjectType.KwtSMS_Cache__c.fields.Value__c.isAccessible()) {
            return null;
        }
        List<KwtSMS_Cache__c> rows = [
            SELECT Value__c FROM KwtSMS_Cache__c
            WHERE Name = :key WITH SECURITY_ENFORCED LIMIT 1
        ];
        return rows.isEmpty() ? null : rows[0].Value__c;
    }

    private static void writeCache(String key, String value) {
        if (!Schema.sObjectType.KwtSMS_Cache__c.isAccessible()
                || !Schema.sObjectType.KwtSMS_Cache__c.isCreateable()
                || !Schema.sObjectType.KwtSMS_Cache__c.isUpdateable()
                || !Schema.sObjectType.KwtSMS_Cache__c.fields.Value__c.isUpdateable()) {
            return;
        }
        saveCache(key, value);
    }

    private static void saveCache(String key, String value) {
        List<KwtSMS_Cache__c> rows = [SELECT Id FROM KwtSMS_Cache__c WHERE Name = :key LIMIT 1];
        if (rows.isEmpty()) {
            insert new KwtSMS_Cache__c(Name = key, Value__c = value);
        } else {
            rows[0].Value__c = value;
            update rows;
        }
    }

    /**
     * Update cached balance after a send.
     */
    public static void updateBalance(Decimal newBalance) {
        KwtSMS_Config__c config = getConfig();
        config.Cached_Balance__c = newBalance;
        saveConfig(config);
    }
}

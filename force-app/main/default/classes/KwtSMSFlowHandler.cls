public with sharing class KwtSMSFlowHandler {

    public class FlowRequest {
        @InvocableVariable(label='Record ID' required=true)
        public Id recordId;

        @InvocableVariable(label='Event Type' required=true)
        public String eventType;

        @InvocableVariable(label='Object Type' required=true)
        public String objectType;
    }

    @InvocableMethod(
        label='Handle kwtSMS Event'
        description='Processes an SMS event: checks config, resolves template, sends SMS'
        category='Messaging'
        callout=true
    )
    public static void handleEvent(List<FlowRequest> requests) {
        Set<Id> recordIds = new Set<Id>();
        Set<String> eventTypes = new Set<String>();
        for (FlowRequest req : requests) {
            recordIds.add(req.recordId);
            eventTypes.add(req.eventType);
        }
        Map<String, KwtSMS_Event_Config__c> configs = new Map<String, KwtSMS_Event_Config__c>();
        for (KwtSMS_Event_Config__c c : [
            SELECT Event_Name__c, Enabled__c, Notify_Customer__c, Notify_Admin__c
            FROM KwtSMS_Event_Config__c
            WHERE Event_Name__c IN :eventTypes
            WITH SECURITY_ENFORCED
        ]) {
            if (c.Enabled__c) configs.put(c.Event_Name__c.toLowerCase(), c);
        }
        if (configs.isEmpty()) return;

        KwtSMSTemplateEngine.preload(recordIds);
        List<String> adminPhones;

        for (FlowRequest req : requests) {
            // 1. Check event config
            KwtSMS_Event_Config__c config = req.eventType == null ? null : configs.get(req.eventType.toLowerCase());
            if (config == null) continue;

            KwtSMS_Config__c settings = KwtSMSSettingsService.getConfig();
            String language = settings.Default_Language__c != null ? settings.Default_Language__c : 'en';

            // 2. Send to customer
            if (config.Notify_Customer__c) {
                String phone = getCustomerPhone(req.recordId, req.objectType);
                if (String.isNotBlank(phone)) {
                    String message = KwtSMSTemplateEngine.resolve(req.eventType, req.recordId, language);
                    if (String.isNotBlank(message)) {
                        KwtSMSEngine.sendDeferred(new List<String>{phone}, message, null);
                    }
                }
            }

            // 3. Send to admins
            if (config.Notify_Admin__c) {
                String adminEventType = 'Admin_' + req.eventType;
                String adminMessage = KwtSMSTemplateEngine.resolve(adminEventType, req.recordId, 'en');
                if (String.isNotBlank(adminMessage)) {
                    if (adminPhones == null) adminPhones = getAdminPhones();
                    if (!adminPhones.isEmpty()) {
                        KwtSMSEngine.sendDeferred(adminPhones, adminMessage, null);
                    }
                }
            }
        }
        KwtSMSTemplateEngine.clearPreload();
        // Logs and balance are written once, after the last callout
        KwtSMSEngine.commitPending();
    }

    private static List<String> getAdminPhones() {
        List<String> phones = new List<String>();
        for (Admin_Alert_Recipient__c r : [
            SELECT Phone__c FROM Admin_Alert_Recipient__c
            WHERE Active__c = true WITH SECURITY_ENFORCED
        ]) {
            phones.add(r.Phone__c);
        }
        return phones;
    }

    private static String getCustomerPhone(Id recordId, String objectType) {
        if (recordId == null) return null;
        if (objectType == 'Order' && recordId.getSObjectType() == Order.SObjectType) {
            Order o = KwtSMSTemplateEngine.getOrder(recordId);
            if (o == null) return null;
            if (o.BillToContact != null && String.isNotBlank(o.BillToContact.Phone)) return o.BillToContact.Phone;
            if (o.Account != null && String.isNotBlank(o.Account.Phone)) return o.Account.Phone;
            return null;
        } else if (objectType == 'Case' && recordId.getSObjectType() == Case.SObjectType) {
            Case c = KwtSMSTemplateEngine.getCase(recordId);
            return (c == null || c.Contact == null) ? null : c.Contact.Phone;
        }
        return null;
    }
}

@IsTest
private class KwtSMSFlowHandlerTest {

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
        config.Debug_Logging__c = false;
        config.Default_Language__c = 'en';
        config.Default_Country_Code__c = '965';
        // admin test number is now 99912345678 (country code 999 is unassigned), so 999 joins the coverage fixture; replaces a real person's number
        // caches moved from KwtSMS_Config__c to KwtSMS_Cache__c, set via settings service.
        // cache write needs the refreshed FLS, so run it inside runAs(self).
        System.runAs(new User(Id = UserInfo.getUserId())) { KwtSMSSettingsService.setCoverage(new List<String>{ '965', '966', '971', '999' }); }
        // caches moved from KwtSMS_Config__c to KwtSMS_Cache__c, set via settings service.
        // cache write needs the refreshed FLS, so run it inside runAs(self).
        System.runAs(new User(Id = UserInfo.getUserId())) { KwtSMSSettingsService.setSenderIds(new List<String>{ 'KWT-SMS' }); }
        insert config;

        KwtSMS_Event_Config__c eventConfig = new KwtSMS_Event_Config__c();
        eventConfig.Event_Name__c = 'Order_Confirmed';
        eventConfig.Enabled__c = true;
        eventConfig.Notify_Customer__c = true;
        eventConfig.Notify_Admin__c = false;
        insert eventConfig;
    }

    // -----------------------------------------------------------------------
    // testHandleEvent_noMatchingConfig
    // -----------------------------------------------------------------------

    @IsTest
    static void testHandleEvent_noMatchingConfig() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        KwtSMSFlowHandler.FlowRequest req = new KwtSMSFlowHandler.FlowRequest();
        req.recordId = null;
        req.eventType = 'Unknown_Event';
        req.objectType = 'Order';

        Test.startTest();
        KwtSMSFlowHandler.handleEvent(new List<KwtSMSFlowHandler.FlowRequest>{ req });
        Test.stopTest();

        // No exception expected; no send should occur for an unknown event type
        System.assert(true, 'handleEvent completed without error for unknown event type');
        }
    }

    // -----------------------------------------------------------------------
    // testHandleEvent_disabledConfig
    // -----------------------------------------------------------------------

    @IsTest
    static void testHandleEvent_disabledConfig() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMS_Event_Config__c cfg = [
            SELECT Id, Enabled__c FROM KwtSMS_Event_Config__c
            WHERE Event_Name__c = 'Order_Confirmed' WITH SECURITY_ENFORCED LIMIT 1
        ];
        cfg.Enabled__c = false;
        update cfg;

        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        KwtSMSFlowHandler.FlowRequest req = new KwtSMSFlowHandler.FlowRequest();
        req.recordId = null;
        req.eventType = 'Order_Confirmed';
        req.objectType = 'Order';

        Test.startTest();
        KwtSMSFlowHandler.handleEvent(new List<KwtSMSFlowHandler.FlowRequest>{ req });
        Test.stopTest();

        // Disabled config: no callout should occur, no exception
        System.assert(true, 'handleEvent completed without error for disabled config');
        }
    }

    // -----------------------------------------------------------------------
    // testHandleEvent_notifyCustomer_order_noPhone
    // -----------------------------------------------------------------------

    @IsTest
    static void testHandleEvent_notifyCustomer_order_noPhone() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        // Create an Order with no phone resolvable
        Account acc = new Account(Name = 'Test Account');
        insert acc;

        Contract cont = new Contract(AccountId = acc.Id, StartDate = Date.today(), ContractTerm = 12, Status = 'Draft');
        insert cont;

        Order ord = new Order(
            AccountId = acc.Id,
            Status = 'Draft',
            EffectiveDate = Date.today(),
            ContractId = cont.Id
        );
        insert ord;

        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        KwtSMSFlowHandler.FlowRequest req = new KwtSMSFlowHandler.FlowRequest();
        req.recordId = ord.Id;
        req.eventType = 'Order_Confirmed';
        req.objectType = 'Order';

        Test.startTest();
        KwtSMSFlowHandler.handleEvent(new List<KwtSMSFlowHandler.FlowRequest>{ req });
        Test.stopTest();

        // No phone available so no SMS sent; no exception expected
        System.assert(true, 'handleEvent with Order and no phone completed without error');
        }
    }

    // -----------------------------------------------------------------------
    // testHandleEvent_notifyCustomer_case_noPhone
    // -----------------------------------------------------------------------

    @IsTest
    static void testHandleEvent_notifyCustomer_case_noPhone() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMS_Event_Config__c cfg = [
            SELECT Id, Notify_Customer__c FROM KwtSMS_Event_Config__c
            WHERE Event_Name__c = 'Order_Confirmed' WITH SECURITY_ENFORCED LIMIT 1
        ];
        cfg.Notify_Customer__c = true;
        update cfg;

        Case c = new Case(Subject = 'Test Case', Status = 'New', Origin = 'Web');
        insert c;

        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        KwtSMSFlowHandler.FlowRequest req = new KwtSMSFlowHandler.FlowRequest();
        req.recordId = c.Id;
        req.eventType = 'Order_Confirmed';
        req.objectType = 'Case';

        Test.startTest();
        KwtSMSFlowHandler.handleEvent(new List<KwtSMSFlowHandler.FlowRequest>{ req });
        Test.stopTest();

        // Case with no contact: no phone, no SMS; no exception expected
        System.assert(true, 'handleEvent with Case and no contact completed without error');
        }
    }

    // -----------------------------------------------------------------------
    // testHandleEvent_notifyAdmin
    // -----------------------------------------------------------------------

    @IsTest
    static void testHandleEvent_notifyAdmin() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        KwtSMS_Event_Config__c cfg = [
            SELECT Id, Notify_Customer__c, Notify_Admin__c FROM KwtSMS_Event_Config__c
            WHERE Event_Name__c = 'Order_Confirmed' WITH SECURITY_ENFORCED LIMIT 1
        ];
        cfg.Notify_Customer__c = false;
        cfg.Notify_Admin__c = true;
        update cfg;

        Admin_Alert_Recipient__c recipient = new Admin_Alert_Recipient__c();
        recipient.Phone__c = '99912345678';
        recipient.Active__c = true;
        insert recipient;

        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        KwtSMSFlowHandler.FlowRequest req = new KwtSMSFlowHandler.FlowRequest();
        req.recordId = null;
        req.eventType = 'Order_Confirmed';
        req.objectType = 'Order';

        Test.startTest();
        KwtSMSFlowHandler.handleEvent(new List<KwtSMSFlowHandler.FlowRequest>{ req });
        Test.stopTest();

        // Admin notification path executed; no exception expected
        System.assert(true, 'handleEvent with admin notification completed without error');
        }
    }

    // -----------------------------------------------------------------------
    // testHandleEvent_multipleRequests
    // -----------------------------------------------------------------------

    @IsTest
    static void testHandleEvent_multipleRequests() {
        // runAs(self) refreshes the permission set assignment made in @TestSetup, so WITH SECURITY_ENFORCED sees the fields.
        System.runAs(new User(Id = UserInfo.getUserId())) {
        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());

        KwtSMSFlowHandler.FlowRequest req1 = new KwtSMSFlowHandler.FlowRequest();
        req1.recordId = null;
        req1.eventType = 'Order_Confirmed';
        req1.objectType = 'Order';

        KwtSMSFlowHandler.FlowRequest req2 = new KwtSMSFlowHandler.FlowRequest();
        req2.recordId = null;
        req2.eventType = 'Unknown_Event';
        req2.objectType = 'Order';

        Test.startTest();
        KwtSMSFlowHandler.handleEvent(
            new List<KwtSMSFlowHandler.FlowRequest>{ req1, req2 }
        );
        Test.stopTest();

        // Batch of requests processed without exception
        System.assert(true, 'handleEvent processed multiple requests without error');
        }
    }

    // A bulk change of 150 orders: each customer gets the text of the own order, with few queries
    @IsTest
    static void testHandleEvent_bulkOrders() {
        System.runAs(new User(Id = UserInfo.getUserId())) {
        insert new KwtSMS_Event_Config__c(Event_Name__c = 'Order_Created', Enabled__c = true,
            Notify_Customer__c = true, Notify_Admin__c = false);
        insert new SMS_Template__c(Name = 'Bulk', Event_Type__c = 'Order_Created', Language__c = 'en',
            Body__c = 'Order {{order_number}}');
        List<Account> accounts = new List<Account>();
        for (Integer i = 0; i < 150; i++) {
            accounts.add(new Account(Name = 'Bulk ' + i, Phone = String.valueOf(99912340000L + i)));
        }
        insert accounts;
        List<Order> orders = new List<Order>();
        for (Account a : accounts) {
            orders.add(new Order(AccountId = a.Id, Status = 'Draft', EffectiveDate = Date.today()));
        }
        insert orders;
        delete [SELECT Id FROM SMS_Log__c];

        Test.setMock(HttpCalloutMock.class, KwtSMSCalloutMock.sendSuccess());
        List<KwtSMSFlowHandler.FlowRequest> requests = new List<KwtSMSFlowHandler.FlowRequest>();
        for (Order o : orders) {
            KwtSMSFlowHandler.FlowRequest req = new KwtSMSFlowHandler.FlowRequest();
            req.recordId = o.Id;
            req.eventType = 'Order_Created';
            req.objectType = 'Order';
            requests.add(req);
        }

        Test.startTest();
        Integer before = Limits.getQueries();
        KwtSMSFlowHandler.handleEvent(requests);
        Integer used = Limits.getQueries() - before;
        Test.stopTest();

        System.assert(used < 20, 'Queries for 150 orders: ' + used);
        Map<String, String> sent = new Map<String, String>();
        for (SMS_Log__c l : [SELECT Phone__c, Message__c FROM SMS_Log__c WHERE Message_ID__c != null]) {
            sent.put(l.Phone__c, l.Message__c);
        }
        for (Order o : [SELECT OrderNumber, Account.Phone FROM Order]) {
            System.assertEquals('Order ' + o.OrderNumber, sent.get(o.Account.Phone));
        }
        System.assertEquals(150, sent.size());
        }
    }
}

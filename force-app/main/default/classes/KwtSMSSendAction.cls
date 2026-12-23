public with sharing class KwtSMSSendAction {

    public class SMSRequest {
        @InvocableVariable(label='Phone Number' required=true)
        public String phoneNumber;

        @InvocableVariable(label='Message Body' required=true)
        public String messageBody;

        @InvocableVariable(label='Sender ID' required=false)
        public String senderId;
    }

    public class SMSResult {
        @InvocableVariable(label='Success')
        public Boolean success;

        @InvocableVariable(label='Message ID')
        public String messageId;

        @InvocableVariable(label='Error Message')
        public String errorMessage;
    }

    @InvocableMethod(
        label='Send SMS via kwtSMS'
        description='Sends an SMS message through the kwtSMS gateway'
        category='Messaging'
        callout=true
    )
    public static List<SMSResult> sendSMS(List<SMSRequest> requests) {
        List<SMSResult> results = new List<SMSResult>();
        List<SMSResult> queued = new List<SMSResult>();

        // One send per request, so every record gets its own text. The engine queues the
        // requests that no longer fit in this transaction.
        for (SMSRequest req : requests) {
            SMSResult res = new SMSResult();
            try {
                List<String> phones = new List<String>{ req.phoneNumber };
                KwtSMSEngine.SendResult sendResult = KwtSMSEngine.sendDeferred(phones, req.messageBody, req.senderId);
                res.success = (sendResult.status == 'Sent');
                res.messageId = sendResult.msgId;
                res.errorMessage = sendResult.errorMessage;
                if (sendResult.queued) {
                    queued.add(res);
                }
            } catch (Exception e) {
                res.success = false;
                res.errorMessage = e.getMessage();
            }
            results.add(res);
        }

        // Enqueue, then write logs and balance once, after the last callout
        if (!KwtSMSEngine.commitPending()) {
            for (SMSResult res : queued) {
                res.success = false;
                res.errorMessage = 'Not sent: the bulk job could not be queued';
            }
        }

        return results;
    }
}

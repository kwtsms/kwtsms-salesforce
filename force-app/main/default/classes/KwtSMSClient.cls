public with sharing class KwtSMSClient {
    private static final String BASE_URL = 'https://www.kwtsms.com/API/';
    private static final Integer TIMEOUT_MS = 30000;
    // integration name and version sent to kwtSMS on every call (User-Agent and the
    // "client" body field), no personal data, so kwtSMS can count accounts per integration.
    // Apex cannot read sfdx-project.json at runtime: keep equal to its versionNumber (major.minor.patch).
    @TestVisible
    private static final String USER_AGENT = 'kwtsms-salesforce/0.7.0';

    // Response wrapper classes
    public class SendResponse {
        public String result;
        public String msgId;
        public Integer numbers;
        // Decimal so decimal credits (1.5) are kept, not truncated
        public Decimal pointsCharged;
        public Decimal balanceAfter;
        public String errorCode;
        public String errorDescription;
    }

    public class BalanceResponse {
        public String result;
        public Decimal available;
        public Decimal purchased;
        public String errorCode;
        public String errorDescription;
    }

    public class ValidateResponse {
        public String result;
        public List<String> okNumbers;
        public List<String> erNumbers;
        public List<String> nrNumbers;
    }

    /**
     * Send SMS to one or more numbers (comma-separated, max 200).
     */
    public static SendResponse send(String mobile, String message,
            String sender, String username, String password, Boolean testMode) {
        Map<String, Object> body = new Map<String, Object>{
            'username' => username,
            'password' => password,
            'sender' => sender,
            'mobile' => mobile,
            'message' => message,
            'test' => testMode ? '1' : '0'
        };
        String responseBody = doPost('send/', body);
        return parseSendResponse(responseBody);
    }

    /**
     * Get account balance.
     */
    public static BalanceResponse getBalance(String username, String password) {
        Map<String, Object> body = new Map<String, Object>{
            'username' => username,
            'password' => password
        };
        String responseBody = doPost('balance/', body);
        return parseBalanceResponse(responseBody);
    }

    /**
     * Get available sender IDs.
     */
    public static List<String> getSenderIds(String username, String password) {
        Map<String, Object> body = new Map<String, Object>{
            'username' => username,
            'password' => password
        };
        String responseBody = doPost('senderid/', body);
        Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(responseBody);
        if (parsed.get('result') == 'OK' && parsed.containsKey('senderid')) {
            List<Object> ids = (List<Object>) parsed.get('senderid');
            List<String> result = new List<String>();
            for (Object id : ids) {
                result.add(String.valueOf(id));
            }
            return result;
        }
        return new List<String>();
    }

    /**
     * Get active country coverage prefixes.
     */
    public static List<String> getCoverage(String username, String password) {
        Map<String, Object> body = new Map<String, Object>{
            'username' => username,
            'password' => password
        };
        String responseBody = doPost('coverage/', body);
        Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(responseBody);
        if (parsed.get('result') == 'OK' && parsed.containsKey('prefixes')) {
            List<Object> prefixes = (List<Object>) parsed.get('prefixes');
            List<String> result = new List<String>();
            for (Object p : prefixes) {
                result.add(String.valueOf(p));
            }
            return result;
        }
        return new List<String>();
    }

    /**
     * Validate phone numbers.
     */
    public static ValidateResponse validateNumbers(String mobile,
            String username, String password) {
        Map<String, Object> body = new Map<String, Object>{
            'username' => username,
            'password' => password,
            'mobile' => mobile
        };
        String responseBody = doPost('validate/', body);
        return parseValidateResponse(responseBody);
    }

    /**
     * What an answer says about the login: false = accepted, true = refused (ERR003), null = nothing.
     */
    public static Boolean loginRefused(String result, String errorCode) {
        if (result == 'OK') {
            return false;
        }
        return errorCode == 'ERR003' ? true : null;
    }

    // These two errors are for kwtSMS to solve, not for the user: point to support
    private static String errorText(Map<String, Object> parsed) {
        String code = (String) parsed.get('code');
        return code == 'ERR005' || code == 'ERR034'
            ? 'kwtSMS did not accept the request. Contact kwtSMS support.'
            : (String) parsed.get('description');
    }

    // Core HTTP POST
    private static String doPost(String endpoint, Map<String, Object> body) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint(BASE_URL + endpoint);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json');
        req.setHeader('Accept', 'application/json');
        // identify the integration in the header and the body.
        req.setHeader('User-Agent', USER_AGENT);
        body.put('client', USER_AGENT);
        req.setTimeout(TIMEOUT_MS);
        req.setBody(JSON.serialize(body));

        Http http = new Http();
        HttpResponse res = http.send(req);

        // kwtSMS sends its error codes with an HTTP 4xx status: read them, they are a clear answer
        Boolean refused = res.getStatusCode() / 100 == 4 && isApiError(res.getBody());
        if (res.getStatusCode() != 200 && !refused) {
            throw new CalloutException('HTTP ' + res.getStatusCode() + ': ' + res.getStatus());
        }
        return res.getBody();
    }

    private static Boolean isApiError(String body) {
        try {
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(body);
            return parsed.get('result') == 'ERROR' && parsed.get('code') != null;
        } catch (Exception e) {
            return false;
        }
    }

    private static SendResponse parseSendResponse(String body) {
        SendResponse resp = new SendResponse();
        Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(body);
        resp.result = (String) parsed.get('result');
        if (resp.result == 'OK') {
            resp.msgId = (String) parsed.get('msg-id');
            resp.numbers = parsed.get('numbers') != null ? Integer.valueOf(parsed.get('numbers')) : 0;
            // parse as Decimal, Integer.valueOf dropped the fraction
            resp.pointsCharged = parsed.get('points-charged') != null ? Decimal.valueOf(String.valueOf(parsed.get('points-charged'))) : 0;
            resp.balanceAfter = parsed.get('balance-after') != null ? Decimal.valueOf(String.valueOf(parsed.get('balance-after'))) : 0;
        } else {
            resp.errorCode = (String) parsed.get('code');
            resp.errorDescription = errorText(parsed);
        }
        return resp;
    }

    private static BalanceResponse parseBalanceResponse(String body) {
        BalanceResponse resp = new BalanceResponse();
        Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(body);
        resp.result = (String) parsed.get('result');
        if (resp.result == 'OK') {
            resp.available = parsed.get('available') != null ? Decimal.valueOf(String.valueOf(parsed.get('available'))) : 0;
            resp.purchased = parsed.get('purchased') != null ? Decimal.valueOf(String.valueOf(parsed.get('purchased'))) : 0;
        } else {
            resp.errorCode = (String) parsed.get('code');
            resp.errorDescription = errorText(parsed);
        }
        return resp;
    }

    private static ValidateResponse parseValidateResponse(String body) {
        ValidateResponse resp = new ValidateResponse();
        Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(body);
        resp.result = (String) parsed.get('result');
        resp.okNumbers = new List<String>();
        resp.erNumbers = new List<String>();
        resp.nrNumbers = new List<String>();
        if (resp.result == 'OK' && parsed.containsKey('mobile')) {
            Map<String, Object> mobile = (Map<String, Object>) parsed.get('mobile');
            if (mobile.containsKey('OK')) {
                for (Object n : (List<Object>) mobile.get('OK')) {
                    resp.okNumbers.add(String.valueOf(n));
                }
            }
            if (mobile.containsKey('ER')) {
                for (Object n : (List<Object>) mobile.get('ER')) {
                    resp.erNumbers.add(String.valueOf(n));
                }
            }
            if (mobile.containsKey('NR')) {
                for (Object n : (List<Object>) mobile.get('NR')) {
                    resp.nrNumbers.add(String.valueOf(n));
                }
            }
        }
        return resp;
    }
}

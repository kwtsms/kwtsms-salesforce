import { LightningElement, track } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import login from '@salesforce/apex/KwtSMSController.login';
import logout from '@salesforce/apex/KwtSMSController.logout';
import reload from '@salesforce/apex/KwtSMSController.reload';
import saveGatewaySettings from '@salesforce/apex/KwtSMSController.saveGatewaySettings';
import sendTestSMS from '@salesforce/apex/KwtSMSController.sendTestSMS';
import getGatewayConfig from '@salesforce/apex/KwtSMSController.getGatewayConfig';
import getAdminRecipients from '@salesforce/apex/KwtSMSController.getAdminRecipients';

import labelGatewayLogin from '@salesforce/label/c.KwtSMS_Tab_Gateway';
import labelUsername from '@salesforce/label/c.KwtSMS_Label_Username';
import labelPassword from '@salesforce/label/c.KwtSMS_Label_Password';
import labelLogin from '@salesforce/label/c.KwtSMS_Btn_Login';
import labelLogout from '@salesforce/label/c.KwtSMS_Btn_Logout';
import labelReload from '@salesforce/label/c.KwtSMS_Btn_Reload';
import labelSave from '@salesforce/label/c.KwtSMS_Btn_Save';
import labelBalance from '@salesforce/label/c.KwtSMS_Label_Balance';
import labelLastSync from '@salesforce/label/c.KwtSMS_Label_LastSync';
import labelSenderId from '@salesforce/label/c.KwtSMS_Label_SenderID';
import labelDefaultCountryCode from '@salesforce/label/c.KwtSMS_Label_DefaultCountryCode';
import labelTestMode from '@salesforce/label/c.KwtSMS_Label_TestMode';
import labelDebugLogging from '@salesforce/label/c.KwtSMS_Label_DebugLogging';
import labelPhone from '@salesforce/label/c.KwtSMS_Label_Phone';
import labelMessage from '@salesforce/label/c.KwtSMS_Label_Message';
import labelSendTestSms from '@salesforce/label/c.KwtSMS_Btn_SendTestSMS';
import labelGatewayTestTitle from '@salesforce/label/c.KwtSMS_GatewayTest_Title';
import labelTestSuccess from '@salesforce/label/c.KwtSMS_GatewayTest_Success';
import labelConnected from '@salesforce/label/c.KwtSMS_Status_Connected';
import labelLoginFailed from '@salesforce/label/c.KwtSMS_Error_LoginFailed';
import labelLoginRefused from '@salesforce/label/c.KwtSMS_Error_LoginRefused';
import labelSendFailed from '@salesforce/label/c.KwtSMS_Error_SendFailed';

const labelDone = 'Done';

export default class KwtsmsGateway extends LightningElement {
    label = {
        gatewayLogin: labelGatewayLogin,
        username: labelUsername,
        password: labelPassword,
        login: labelLogin,
        logout: labelLogout,
        reload: labelReload,
        save: labelSave,
        balance: labelBalance,
        lastSync: labelLastSync,
        senderId: labelSenderId,
        defaultCountryCode: labelDefaultCountryCode,
        testMode: labelTestMode,
        debugLogging: labelDebugLogging,
        phone: labelPhone,
        message: labelMessage,
        sendTestSms: labelSendTestSms,
        gatewayTestTitle: labelGatewayTestTitle,
        testSuccess: labelTestSuccess,
        loginFailed: labelLoginFailed,
        sendFailed: labelSendFailed
    };

    // Expose labels as individual getters for template binding
    get labelGatewayLogin() { return labelGatewayLogin; }
    get labelUsername() { return labelUsername; }
    get labelPassword() { return labelPassword; }
    get labelLogin() { return labelLogin; }
    get labelLogout() { return labelLogout; }
    get labelReload() { return labelReload; }
    get labelSave() { return labelSave; }
    get labelBalance() { return labelBalance; }
    get labelLastSync() { return labelLastSync; }
    get labelSenderId() { return labelSenderId; }
    get labelDefaultCountryCode() { return labelDefaultCountryCode; }
    get labelTestMode() { return labelTestMode; }
    get labelDebugLogging() { return labelDebugLogging; }
    get labelPhone() { return labelPhone; }
    get labelMessage() { return labelMessage; }
    get labelSendTestSms() { return labelSendTestSms; }
    get labelLoginRefused() { return labelLoginRefused; }
    get labelGatewayTestTitle() { return labelGatewayTestTitle; }

    // State
    @track isConnected = false;
    @track loginRefused = false;
    @track isLoading = true;
    @track username = '';
    @track password = '';
    @track balance = 0;
    @track lastSync;
    @track senderIdOptions = [];
    @track selectedSenderId;
    @track countryCodeOptions = [];
    @track selectedCountryCode;
    @track testMode = true;
    @track debugLogging = true;

    // Test SMS
    @track testPhone = '';
    @track testMessage = '';
    @track testResult;
    @track testSuccess = false;
    @track loginError;

    connectedCallback() {
        this.testMessage = this.defaultTestMessage;
        this.loadConfig();
    }

    async loadConfig() {
        this.isLoading = true;
        try {
            const config = await getGatewayConfig();
            if (config && config.gatewayConnected) {
                this.isConnected = true;
                this.applyConfig(config);

                try {
                    const recipients = await getAdminRecipients();
                    if (recipients && recipients.length > 0) {
                        this.testPhone = recipients[0].Phone__c || '';
                    }
                } catch (recipientError) {
                    // Non-critical, leave testPhone empty
                }
            } else {
                this.isConnected = false;
            }
        } catch (error) {
            this.isConnected = false;
        } finally {
            this.isLoading = false;
        }
    }

    applyConfig(config) {
        this.loginRefused = config.loginRefused === true;
        this.balance = config.balance || 0;
        this.lastSync = config.lastSync || '';
        this.selectedSenderId = config.senderId;
        this.selectedCountryCode = config.defaultCountryCode;
        this.testMode = config.testMode !== false;
        this.debugLogging = config.debugLogging === true;
        this.senderIdOptions = this.toOptions(config.senderIds, config.senderId);
        this.countryCodeOptions = this.toOptions(config.coverage, config.defaultCountryCode);
    }

    // The saved value stays in the list, so saving other settings never clears it
    toOptions(values, saved) {
        const list = [...(values || [])];
        if (saved && !list.includes(saved)) list.unshift(saved);
        return list.map(value => ({ label: value, value }));
    }

    get formattedLastSync() {
        return this.lastSync ? new Date(this.lastSync).toLocaleString() : '';
    }

    get formattedBalance() {
        return new Intl.NumberFormat().format(this.balance || 0);
    }

    get defaultTestMessage() {
        return 'kwtSMS Gateway Test - ' + new Date().toISOString().replace('T', ' ').substring(0, 19);
    }

    get testResultClass() {
        return this.testSuccess
            ? 'kwtsms-test-result kwtsms-test-result--success'
            : 'kwtsms-test-result kwtsms-test-result--error';
    }

    async handleLogin() {
        this.isLoading = true;
        this.loginError = null;
        try {
            const result = await login({ username: this.username, password: this.password });
            if (result && result.success) {
                this.password = '';
                // The server saves the new state in the background: show the answer now
                const config = await getGatewayConfig();
                this.applyConfig({
                    ...config,
                    loginRefused: false,
                    balance: result.balance,
                    senderIds: result.senderIds,
                    coverage: result.coverage,
                    lastSync: new Date().toISOString()
                });
                this.isConnected = true;
                this.dispatchEvent(new ShowToastEvent({
                    title: labelGatewayLogin,
                    message: labelConnected,
                    variant: 'success'
                }));
            } else {
                this.loginError = (result && result.error) ? result.error : labelLoginFailed;
            }
        } catch (error) {
            this.loginError = (error && error.body && error.body.message) ? error.body.message : labelLoginFailed;
        } finally {
            this.isLoading = false;
        }
    }

    async handleLogout() {
        this.isLoading = true;
        try {
            await logout();
            this.isConnected = false;
            this.username = '';
            this.password = '';
            this.balance = 0;
            this.lastSync = null;
            this.senderIdOptions = [];
            this.selectedSenderId = null;
            this.countryCodeOptions = [];
            this.selectedCountryCode = null;
            this.testMode = true;
            this.debugLogging = true;
            this.loginError = null;
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({
                title: labelLogout,
                message: (error && error.body && error.body.message) ? error.body.message : labelSendFailed,
                variant: 'error'
            }));
        } finally {
            this.isLoading = false;
        }
    }

    async handleReload() {
        this.isLoading = true;
        try {
            const result = await reload();
            await this.loadConfig();
            if (result && result.loginRefused) {
                this.dispatchEvent(new ShowToastEvent({
                    title: labelReload,
                    message: labelLoginRefused,
                    variant: 'error'
                }));
                return;
            }
            this.dispatchEvent(new ShowToastEvent({
                title: labelReload,
                message: labelDone,
                variant: 'success'
            }));
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({
                title: labelReload,
                message: (error && error.body && error.body.message) ? error.body.message : labelSendFailed,
                variant: 'error'
            }));
        } finally {
            this.isLoading = false;
        }
    }

    async handleSaveSettings() {
        this.isLoading = true;
        try {
            await saveGatewaySettings({
                senderId: this.selectedSenderId,
                defaultCountryCode: this.selectedCountryCode,
                testMode: this.testMode,
                debugLogging: this.debugLogging
            });
            this.dispatchEvent(new ShowToastEvent({
                title: labelSave,
                message: labelDone,
                variant: 'success'
            }));
        } catch (error) {
            this.dispatchEvent(new ShowToastEvent({
                title: labelSave,
                message: (error && error.body && error.body.message) ? error.body.message : labelSendFailed,
                variant: 'error'
            }));
        } finally {
            this.isLoading = false;
        }
    }

    async handleSendTestSMS() {
        this.isLoading = true;
        this.testResult = null;
        this.testSuccess = false;
        try {
            const result = await sendTestSMS({
                phone: this.testPhone,
                message: this.testMessage || this.defaultTestMessage
            });
            if (result && result.success) {
                this.testSuccess = true;
                this.testResult = labelTestSuccess + (result.msgId ? ' (ID: ' + result.msgId + ')' : '');
            } else {
                this.testSuccess = false;
                this.testResult = (result && result.errorMessage) ? result.errorMessage : labelSendFailed;
            }
        } catch (error) {
            this.testSuccess = false;
            this.testResult = (error && error.body && error.body.message) ? error.body.message : labelSendFailed;
        } finally {
            await this.refreshLoginState();
            this.isLoading = false;
        }
    }

    // A send can show that kwtSMS refuses, or accepts again, the saved login
    async refreshLoginState() {
        try {
            const config = await getGatewayConfig();
            this.loginRefused = config.loginRefused === true;
        } catch (error) {
            // Non-critical, the notice stays as it is
        }
    }

    // Input handlers
    handleUsernameChange(event) { this.username = event.target.value; }
    handlePasswordChange(event) { this.password = event.target.value; }
    handleSenderIdChange(event) { this.selectedSenderId = event.detail.value; }
    handleCountryCodeChange(event) { this.selectedCountryCode = event.detail.value; }
    handleTestModeChange(event) { this.testMode = event.target.checked; }
    handleDebugLoggingChange(event) { this.debugLogging = event.target.checked; }
    handleTestPhoneChange(event) { this.testPhone = event.target.value; }
    handleTestMessageChange(event) { this.testMessage = event.target.value; }
}
